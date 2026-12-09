# GitHub Actions -> AWS without long-lived keys: the workflow gets a short-lived
# OIDC token from GitHub and exchanges it for this role (sts:AssumeRoleWithWebIdentity).
resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1", "1c58a3a8518e8759bf075b76b750d4f2df264fcd"]
}

resource "aws_iam_role" "github_actions" {
  name        = "${var.prefix}-gha-deploy"
  description = "Assumed by GitHub Actions (OIDC) to push images to ECR and deploy via SSM"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com" }
        # Only this repo, and only main, release tags or the protected "prod" environment.
        StringLike = {
          # Both subject formats: classic (owner/repo) and immutable IDs (owner@id/repo@id).
          "token.actions.githubusercontent.com:sub" = flatten([
            for repo in [var.github_repo, var.github_repo_with_ids] : [
              "repo:${repo}:ref:refs/heads/main",
              "repo:${repo}:ref:refs/tags/v*",
              "repo:${repo}:environment:prod",
            ]
          ])
        }
      }
    }]
  })
}

# Accepted: ecr:GetAuthorizationToken and ssm:GetCommandInvocation do not support resource-level permissions.
#trivy:ignore:aws-iam-no-policy-wildcards
resource "aws_iam_role_policy" "github_actions" {
  name = "${var.prefix}-gha-deploy"
  role = aws_iam_role.github_actions.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "EcrLogin"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "EcrPushOnlyThisRepo"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:BatchGetImage", "ecr:DescribeImages",
        ]
        Resource = aws_ecr_repository.app.arn
      },
      {
        Sid    = "DeployViaSsmOnTheServerOnly"
        Effect = "Allow"
        Action = ["ssm:SendCommand"]
        Resource = [
          "arn:aws:ssm:${var.region}::document/AWS-RunShellScript",
          "arn:aws:ec2:${var.region}:${data.aws_caller_identity.current.account_id}:instance/${aws_instance.server.id}",
        ]
      },
      {
        Sid      = "ReadDeployResult"
        Effect   = "Allow"
        Action   = ["ssm:GetCommandInvocation", "ssm:ListCommandInvocations"]
        Resource = "*"
      },
    ]
  })
}

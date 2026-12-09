data "aws_caller_identity" "current" {}

# One role for both k3s nodes. Pods use it through the node's instance metadata,
# so no AWS keys exist on any VM, in any pod or in git.
resource "aws_iam_role" "node" {
  name        = "${var.prefix}-node-role"
  description = "k3s nodes: SSM access, ECR pulls, CloudWatch logs, S3 backups, SSM secrets"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# Session Manager instead of SSH.
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Pull images from ECR.
resource "aws_iam_role_policy_attachment" "ecr_read" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

# Accepted: object keys, log streams and parameters are created at runtime; every wildcard is scoped to one bucket, one log group or one parameter path.
#trivy:ignore:aws-iam-no-policy-wildcards
resource "aws_iam_role_policy" "node_app" {
  name = "${var.prefix}-node-app"
  role = aws_iam_role.node.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "BackupsBucketList"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.backups.arn
      },
      {
        Sid      = "BackupsReadWrite"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject"]
        Resource = "${aws_s3_bucket.backups.arn}/*"
      },
      {
        Sid      = "PodLogsToCloudWatch"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
        Resource = [aws_cloudwatch_log_group.k8s.arn, "${aws_cloudwatch_log_group.k8s.arn}:*"]
      },
      {
        Sid      = "ReadProjectSecrets"
        Effect   = "Allow"
        Action   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
        Resource = "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter/${var.prefix}/*"
      },
    ]
  })
}

resource "aws_iam_instance_profile" "node" {
  name = "${var.prefix}-node-profile"
  role = aws_iam_role.node.name
}

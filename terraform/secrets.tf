# Secret placeholders in SSM Parameter Store (SecureString, standard tier: free).
# Terraform creates them with a dummy value and then ignores the value:
# real secrets are set outside Terraform (aws ssm put-parameter ...),
# so they never appear in git or in .tf files.
locals {
  app_secrets = toset([
    "db_password",           # app_rw: the role the app connects as
    "db_ro_password",        # app_ro: reporting / Grafana
    "db_admin_password",     # admin: DDL
    "db_superuser_password", # postgres superuser inside the StatefulSet
    "secret_key",            # SECRET_KEY of the app (>= 32 chars)
    "grafana_admin_password",
  ])
}

resource "aws_ssm_parameter" "app" {
  for_each = local.app_secrets

  name        = "/${var.prefix}/${each.key}"
  description = "Set the real value with: aws ssm put-parameter --overwrite"
  type        = "SecureString"
  value       = "CHANGE_ME"

  lifecycle {
    ignore_changes = [value]
  }
}

# The k3s join token is generated here and stored only in SSM and in the
# local (git-ignored) state; the nodes read it at boot with their IAM role.
resource "random_password" "k3s_token" {
  length  = 48
  special = false
}

resource "aws_ssm_parameter" "k3s_token" {
  name        = "/${var.prefix}/k3s_token"
  description = "k3s cluster join token"
  type        = "SecureString"
  value       = random_password.k3s_token.result
}

# Accepted: default CloudWatch encryption; a customer-managed KMS key costs money outside the free tier.
#trivy:ignore:aws-cloudwatch-log-group-customer-key
resource "aws_cloudwatch_log_group" "k8s" {
  name              = "/${var.prefix}/k8s"
  retention_in_days = var.log_retention_days
}

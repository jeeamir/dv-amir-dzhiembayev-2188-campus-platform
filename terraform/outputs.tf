output "vpc_id" {
  description = "VPC with the variant CIDR"
  value       = aws_vpc.main.id
}

output "vpc_cidr" {
  description = "Variant vpc_cidr"
  value       = aws_vpc.main.cidr_block
}

output "public_subnet_id" {
  description = "Public subnet (k3s server)"
  value       = aws_subnet.public.id
}

output "private_subnet_id" {
  description = "Private subnet (k3s agent, database)"
  value       = aws_subnet.private.id
}

output "server_instance_id" {
  description = "k3s server; connect with: aws ssm start-session --target <id>"
  value       = aws_instance.server.id
}

output "agent_instance_id" {
  description = "k3s agent (private); connect with: aws ssm start-session --target <id>"
  value       = aws_instance.agent.id
}

output "server_public_ip" {
  description = "Elastic IP of the server: the app is served here on 80/443"
  value       = aws_eip.server.public_ip
}

output "agent_private_ip" {
  description = "Private IP of the agent (no public IP exists)"
  value       = aws_instance.agent.private_ip
}

output "app_url" {
  description = "Public URL of the app through the ingress"
  value       = "http://${aws_eip.server.public_ip}"
}

output "ecr_repository_url" {
  description = "Push images here, tagged with the git SHA and the semver tag"
  value       = aws_ecr_repository.app.repository_url
}

output "backup_bucket" {
  description = "S3 bucket for DB backups (objects expire after backup_retention_days)"
  value       = aws_s3_bucket.backups.bucket
}

output "log_group" {
  description = "CloudWatch log group for pod logs"
  value       = aws_cloudwatch_log_group.k8s.name
}

output "node_role_name" {
  description = "IAM role of both nodes (no AWS keys on the VMs)"
  value       = aws_iam_role.node.name
}

output "ssm_parameter_prefix" {
  description = "All secrets live under this SSM path"
  value       = "/${var.prefix}/"
}

output "kubectl_tunnel_command" {
  description = "Run in a separate terminal, then use kubectl against https://127.0.0.1:6443"
  value       = "aws ssm start-session --region ${var.region} --target ${aws_instance.server.id} --document-name AWS-StartPortForwardingSession --parameters portNumber=6443,localPortNumber=6443"
}

output "github_actions_role_arn" {
  description = "Set as the GitHub repository variable AWS_ROLE_ARN"
  value       = aws_iam_role.github_actions.arn
}

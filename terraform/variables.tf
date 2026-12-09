variable "prefix" {
  description = "Variant resource_prefix: the start of every cloud and Kubernetes resource name"
  type        = string
  default     = "dv-amir-dzhiembayev-2188"
}

variable "region" {
  description = "AWS region for all resources (the only region the account allows: org SCP denies the others)"
  type        = string
  default     = "ap-southeast-2"
}

variable "vpc_cidr" {
  description = "Variant vpc_cidr"
  type        = string
  default     = "10.75.0.0/16"
}

variable "public_subnet_cidr" {
  description = "Public subnet: k3s server node (ingress on 80/443, NAT for the private subnet)"
  type        = string
  default     = "10.75.1.0/24"
}

variable "private_subnet_cidr" {
  description = "Private subnet: k3s agent node and the database, no public IPs"
  type        = string
  default     = "10.75.2.0/24"
}

variable "server_instance_type" {
  description = "EC2 type of the k3s server (control plane, ingress, monitoring); free-tier eligible, 4 GB RAM"
  type        = string
  default     = "c7i-flex.large"
}

variable "agent_instance_type" {
  description = "EC2 type of the k3s agent (app replicas, PostgreSQL); free-tier eligible, 2 GB RAM"
  type        = string
  default     = "t3.small"
}

variable "root_volume_gb" {
  description = "Encrypted gp3 root disk size of each node"
  type        = number
  default     = 20
}

variable "k3s_channel" {
  description = "k3s release channel installed by user data"
  type        = string
  default     = "stable"
}

variable "backup_retention_days" {
  description = "Variant backup_retention_days: backups in S3 expire after this many days"
  type        = number
  default     = 7
}

variable "log_retention_days" {
  description = "How long CloudWatch Logs keeps pod logs (short: enough to debug, cheap)"
  type        = number
  default     = 7
}

variable "github_repo" {
  description = "owner/name of the GitHub repo whose Actions may assume the CI role (OIDC)"
  type        = string
  default     = "jeeamir/dv-amir-dzhiembayev-2188-campus-platform"
}

variable "github_repo_with_ids" {
  description = "Same repo in GitHub's immutable-ID subject format (owner@owner_id/repo@repo_id), seen in CloudTrail"
  type        = string
  default     = "jeeamir@155075634/dv-amir-dzhiembayev-2188-campus-platform@1470229565"
}

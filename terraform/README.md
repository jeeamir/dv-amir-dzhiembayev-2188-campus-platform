# Terraform: the whole AWS platform

Creates, in `ap-southeast-2` (the only region allowed for this account by an organization SCP), everything with the prefix `dv-amir-dzhiembayev-2188`:

| File | What |
|---|---|
| `network.tf` | VPC `10.75.0.0/16`, public `10.75.1.0/24` + private `10.75.2.0/24` subnets (one AZ), IGW, route tables; private egress via the NAT on the k3s server; default SG locked |
| `security.tf` | server SG: only 80/443 from the internet; agent SG: only from the VPC. No SSH, no public Kubernetes API |
| `iam.tf` | one node role + instance profile: SSM Session Manager, ECR pull, CloudWatch logs, S3 backups, read `/prefix/*` SSM secrets. No keys on VMs |
| `registry.tf` | ECR repo (immutable tags, scan on push, keep last 20) |
| `storage.tf` | S3 backup bucket: private, encrypted, versioned, objects expire after `backup_retention_days` (7) |
| `secrets.tf` | SSM SecureString placeholders (values set outside Terraform), k3s join token, CloudWatch log group |
| `compute.tf` | k3s server (public subnet, Elastic IP, NAT instance) + k3s agent (private subnet) with encrypted disks and IMDSv2; bootstrapped by `templates/*.tftpl` |
| `outputs.tf` | IDs, IPs, URLs and the kubectl tunnel command |

## Use

```bash
cd terraform
terraform init
terraform fmt -check && terraform validate
terraform plan
terraform apply
terraform output
```

State is local and git-ignored (`*.tfstate`). No variables are required; all defaults are the variant values.

## Access (no SSH)

```bash
brew install --cask session-manager-plugin
aws ssm start-session --target $(terraform output -raw server_instance_id)
```

kubectl: run `terraform output -raw kubectl_tunnel_command` in one terminal, copy
`/etc/rancher/k3s/k3s.yaml` from the server to `~/.kube/config` (server stays `https://127.0.0.1:6443`).

## Set the real secrets (once, outside Terraform)

```bash
aws ssm put-parameter --overwrite --type SecureString --name /dv-amir-dzhiembayev-2188/db_password --value '...'
```

## Teardown

```bash
terraform destroy
```

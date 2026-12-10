# Cost estimate and teardown

Region `ap-southeast-2`, on-demand prices. **Verify every line in the AWS Pricing Calculator
(https://calculator.aws) and replace the numbers with the calculator's result before submitting.**

| Item | Size | Approx. price | Per month (730 h) |
|---|---|---|---|
| EC2 server | c7i-flex.large | ~$0.10 / h | ~$76 |
| EC2 agent | t3.small | ~$0.026 / h | ~$19 |
| Public IPv4 (Elastic IP) | 1 | $0.005 / h | ~$3.7 |
| EBS gp3 | 2 × 20 GB | ~$0.096 / GB-month | ~$3.8 |
| ECR | < 1 GB | ~$0.10 / GB-month | < $0.1 |
| S3 backups | KBs, 7-day expiry | ~$0.025 / GB-month | < $0.1 |
| CloudWatch Logs | < 1 GB ingested | free tier 5 GB | ~$0 |
| SSM Parameter Store | 7 standard parameters | free | $0 |
| **Total if left running** | | | **≈ $105 / month** |

**Actual project cost:** the platform ran for about 3 days ≈ **$10–15**, paid from the AWS Free plan credit
($100). Not used on purpose: NAT Gateway (~$33/month), EKS control plane ($73/month), ALB, RDS, Secrets Manager.

## Teardown (end of the project)

```bash
cd terraform && terraform destroy
```

Destroyed: 2 EC2 instances, Elastic IP, VPC with subnets/IGW/routes/security groups, ECR repository with images,
S3 backup bucket with backups, SSM parameters, CloudWatch log group, IAM roles/profile and the OIDC provider.
Proof: _add the `Destroy complete! Resources: N destroyed.` output and an empty EC2 console screenshot here._

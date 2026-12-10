# 0005. Access without SSH, CD through SSM, and the region

- Status: accepted
- Date: 2026-12-09

## Context
The assignment prefers "no SSH at all". The developer works from changing networks (home, university), so an
IP-allowlisted SSH or Kubernetes API would break often. The AWS account belongs to an organization whose SCP
denies EC2 in every region except `ap-southeast-2` (verified with `ec2 describe-availability-zones` per region).

## Decision
- Security groups open **only 80/443**; no port 22, no public 6443.
- Admin shell: `aws ssm start-session`; kubectl: SSM port forwarding to 6443.
- CD: GitHub Actions assumes an IAM role via **OIDC** (trust limited to this repo's `main`, `v*` tags and the `prod`
  environment, both subject formats incl. immutable IDs) and deploys with **SSM Run Command** on the server only.
- Region: `ap-southeast-2` for everything.

## Consequences
- + No keys in GitHub, no SSH keys to manage, no attack surface except the ingress.
- + Every admin and CI action is authenticated by IAM and logged in CloudTrail.
- − Higher latency from Almaty to Sydney (irrelevant for this workload).

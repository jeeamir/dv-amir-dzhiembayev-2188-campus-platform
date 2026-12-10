# 0003. Secrets: SSM Parameter Store and a sync step into Kubernetes Secrets

- Status: accepted
- Date: 2026-12-09

## Context
All secrets (DB passwords, `SECRET_KEY`, Grafana admin) must live in a cloud secret manager and reach pods without
appearing in git, images, Terraform state in git or CI logs. Rotation must be shown.

## Decision
- Store secrets in **SSM Parameter Store SecureString** under `/dv-amir-dzhiembayev-2188/` (standard tier is free;
  Secrets Manager costs $0.40/secret/month).
- Terraform creates **placeholders** (`CHANGE_ME`, `ignore_changes = [value]`); `ops/init-secrets.sh` sets random
  values that meet the password policy, without printing them.
- `ops/sync-secrets.sh` runs on the server (node IAM role can only *read* `/prefix/*`) and creates Kubernetes Secrets;
  pods mount them as **files** (`DB_PASSWORD_FILE`, `SECRET_KEY_FILE`), never as env values.
- Chosen over External Secrets Operator to keep the cluster small; the sync runs on every deploy.
- Rotation: `ops/rotate-db-password.sh` → new value in SSM → sync → `ALTER ROLE app_rw` → rolling restart.

## Consequences
- + No secret in git, images or CI; the laptop needs AWS credentials, CI needs none (OIDC).
- − Secrets are refreshed on deploy/rotation, not continuously (ESO would poll SSM).

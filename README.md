# Recipe book — production platform on AWS (k3s, Terraform, GitHub Actions)

CSS4003 DevOps 2 final project · **Jiyembayev Amir** · variant prefix `dv-amir-dzhiembayev-2188`

A small FastAPI service (recipes: title, ingredients, cook time, servings) and **everything a team needs to run it in
production**: a Terraform-built AWS network and a 2-node k3s cluster, a self-hosted PostgreSQL with least-privilege
roles and nightly backups, secrets in SSM Parameter Store, security gates in CI, OIDC-based CD, Prometheus/Grafana
monitoring with alerts and central logs in CloudWatch.

- **App:** `http://<server_public_ip>/` · API docs `/docs` · metrics `/metrics`
- **Grafana:** `http://<server_public_ip>/grafana` (dashboard *Recipe book - RED, pods, nodes, DB*)
- **Demo video:** https://youtu.be/umvhicKtXWA
- **Decisions:** [docs/adr](docs/adr) · **Cost:** [docs/cost.md](docs/cost.md) · **Changes:** [CHANGELOG.md](CHANGELOG.md)

## Variant

| Field | Value | Where it is applied |
|---|---|---|
| theme | Recipe book | `APP_NAME`, `/api/recipes`, `Recipe` model, this README |
| resource_prefix | `dv-amir-dzhiembayev-2188` | every AWS resource (`terraform/variables.tf`), k8s namespace and objects |
| vpc_cidr | `10.75.0.0/16` | `terraform/network.tf` (public `10.75.1.0/24`, private `10.75.2.0/24`) |
| db_engine | postgresql | `k8s/postgres.yaml` (PostgreSQL 17, StatefulSet + PVC) |
| clickhouse_required | no | not deployed |
| cluster | k3s-2-nodes | `terraform/compute.tf`: server (public subnet) + agent (private subnet) |
| logging_stack | cloud-logging-fluentbit | `monitoring/fluent-bit.values.yaml` → CloudWatch `/dv-amir-dzhiembayev-2188/k8s` |
| password_min_length | 15 | `app/config.py`, `app/security.py`, `k8s/postgres/initdb.sh`, CI `password-policy` |
| password_require_symbol | yes | same places (`PASSWORD_REQUIRE_SYMBOL=true`) |
| hpa_cpu_target | 60 % | `k8s/hpa.yaml` |
| alert_error_rate_pct | 3 % | `monitoring/alerts.yaml` → `HighErrorRate` |
| alert_p95_ms | 500 ms | `monitoring/alerts.yaml` → `HighLatencyP95` |
| backup_cron_utc | `29 4 * * *` | `k8s/backup-cronjob.yaml` (`timeZone: Etc/UTC`) |
| backup_retention_days | 7 | `terraform/storage.tf` S3 lifecycle rule |

## Architecture

```mermaid
flowchart LR
  user([Users]) -->|HTTP 80/443| eip[Elastic IP]
  subgraph aws[AWS ap-southeast-2 · VPC 10.75.0.0/16]
    subgraph pub[Public subnet 10.75.1.0/24]
      server[k3s server VM\nTraefik ingress · NAT instance\nPrometheus · Grafana · Alertmanager]
    end
    subgraph priv[Private subnet 10.75.2.0/24 · no public IPs]
      agent[k3s agent VM\nPostgreSQL StatefulSet + PVC\napp replicas]
    end
    eip --> server
    server <-->|flannel / k3s| agent
    agent -->|egress via NAT| server
  end
  server & agent -->|node IAM role| ecr[(ECR\nimmutable tags)]
  server & agent -->|node IAM role| ssm[(SSM Parameter Store\nSecureString secrets)]
  agent -->|CronJob 29 4 * * *| s3[(S3 backups\n7-day lifecycle)]
  server & agent -->|Fluent Bit| cw[(CloudWatch Logs\n7-day retention)]
  gh[GitHub Actions] -->|OIDC, no keys| ecr
  gh -->|SSM Run Command| server
  admin([Admin laptop]) -->|SSM Session Manager, no SSH| server
```

**Public vs private:** only the Elastic IP of the server accepts traffic from the internet, and only on 80/443.
There is no SSH and no public Kubernetes API (admin access = SSM Session Manager, authenticated by IAM).
The database runs on the agent in the private subnet behind a ClusterIP Service and a NetworkPolicy; port 5432 is
closed in every security group.

## Repository layout

| Path | What |
|---|---|
| `app/`, `tests/` | the FastAPI service and its tests |
| `terraform/` | the whole AWS platform as code ([terraform/README.md](terraform/README.md)) |
| `k8s/` | Kubernetes manifests (Kustomize): app, PostgreSQL, ingress, HPA, NetworkPolicy, backup CronJob, DB exporter |
| `monitoring/` | kube-prometheus-stack and Fluent Bit values, ServiceMonitors, alert rules, Grafana dashboard JSON |
| `ops/` | operations scripts (all `set -euo pipefail`, usage messages, non-zero exit codes) |
| `.github/workflows/` | `ci.yml` (PR gates) and `cd.yml` (build → push → deploy, releases, rollback) |
| `scripts/` | CI password-policy gate |
| `docs/adr/` | architecture decision records |

## Deploy from zero

Prerequisites: AWS CLI (admin IAM user, region `ap-southeast-2`), Terraform ≥ 1.6, `session-manager-plugin`.

```bash
# 1. Infrastructure: VPC, 2 VMs with k3s (bootstrapped by user data), ECR, S3, IAM, SSM placeholders, OIDC role
cd terraform && terraform init && terraform apply && cd ..

# 2. Secrets: strong random values (policy: >= 15 chars + symbol) into SSM, never printed, never in git
bash ops/init-secrets.sh

# 3. GitHub: repo variables AWS_ROLE_ARN and SERVER_INSTANCE_ID (from terraform output),
#    environment "prod" with a required reviewer

# 4. Deploy: merge to main (or re-run the cd workflow) -> image pushed to ECR with the git SHA -> deployed via SSM

# 5. Monitoring + logging (on the server, through SSM)
aws ssm start-session --target "$(terraform -chdir=terraform output -raw server_instance_id)"
sudo bash /opt/recipe-book/ops/install-observability.sh
```

## CI/CD

| Trigger | What happens |
|---|---|
| every PR | `lint-test`, `pip-audit`, `gitleaks` (whole history), `password-policy`, `iac-scan` (Trivy config), `image-scan` (Trivy, HIGH/CRITICAL fail). All are **required** checks on protected `main`. |
| merge to `main` | `cd`: build → push `ECR:<git-sha>` → deploy through SSM Run Command (`ops/remote-deploy.sh` → `ops/deploy.sh`) |
| tag `v*` | `release` (environment **prod**, manual approval): add the semver tag to the same image digest, deploy it, create the GitHub Release |
| manual run of `cd` | `rollback`: deploy any existing tag (approval required) |

AWS access from GitHub uses **OIDC** only (`terraform/github_oidc.tf`); no AWS keys are stored in GitHub.

## Rollback

```bash
# fastest: previous ReplicaSet (on the server)
sudo k3s kubectl -n dv-amir-dzhiembayev-2188 rollout undo deployment/dv-amir-dzhiembayev-2188-app
# or redeploy a known-good tag: GitHub → Actions → cd → Run workflow → image_tag = v0.2.0 (approval in prod)
```

## Operations

Run from the laptop (the script runs on the server through SSM): `SERVER_INSTANCE_ID=i-... ops/remote-run.sh <script>`

| Script | Purpose |
|---|---|
| `ops/healthcheck.sh <url>` | `/healthz` + `/readyz` from outside (exit 1 if unhealthy) |
| `ops/backup.sh` | run the backup CronJob now and list backups in S3 |
| `ops/restore.sh [s3-key]` | restore the latest (or a given) backup |
| `ops/db-privileges-check.sh` | proves `app_ro` cannot INSERT and `app_rw` cannot DROP/CREATE |
| `ops/rotate-db-password.sh` | new `app_rw` password → SSM → Secret → `ALTER ROLE` → rolling restart |
| `ops/sync-secrets.sh` | SSM Parameter Store → Kubernetes Secrets |
| `ops/install-observability.sh` | install/upgrade Prometheus, Grafana, alerts, dashboard, Fluent Bit |

## Troubleshooting: the app is down

```bash
bash ops/healthcheck.sh http://<server_public_ip>          # which check fails: process (/healthz) or DB (/readyz)?
aws ssm start-session --target <server_instance_id>          # shell on the server, no SSH
alias k='sudo k3s kubectl -n dv-amir-dzhiembayev-2188'
k get pods -o wide                                           # CrashLoopBackOff? Pending? on which node?
k describe pod <pod>                                         # events: image pull, probes, OOMKilled, scheduling
k logs deploy/dv-amir-dzhiembayev-2188-app --tail=100        # JSON logs with request_id
k logs statefulset/dv-amir-dzhiembayev-2188-postgres --tail=50
sudo k3s kubectl get nodes                                   # both nodes Ready?
sudo systemctl status k3s ; sudo journalctl -u k3s --since -15min    # k3s itself (agent: k3s-agent)
ss -ltnp | grep -E ':80|:443|:6443'                          # Traefik / API server listening?
curl -s localhost:80/healthz -H 'Host: x'                    # ingress from inside the server
sudo tail -100 /var/log/cloud-init-output.log                # first-boot (user data) problems
```

Logs of all pods are also searchable in CloudWatch Logs Insights (`/dv-amir-dzhiembayev-2188/k8s`), e.g.
`filter request_id = "<id>"`; the app returns the id in the `x-request-id` response header.

## Teardown

```bash
cd terraform && terraform destroy     # removes everything, including the ECR images and S3 backups
```

## Run the app locally

```bash
cp .env.example .env && docker compose up --build      # app + PostgreSQL on :8000
make venv && make test && make lint
```

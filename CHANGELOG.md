# Changelog

All notable changes. Format: [Keep a Changelog](https://keepachangelog.com/), versions: [SemVer](https://semver.org/).
Every release tag points to a commit on `main` whose image was built by CD; the release adds the semver tag to the
same image digest in ECR.

## [v0.3.0] - 2026-12-10
### Added
- Monitoring: kube-prometheus-stack (Prometheus, Alertmanager, Grafana at `/grafana`, node-exporter,
  kube-state-metrics), postgres-exporter logging in as read-only `app_ro`, ServiceMonitors.
- Grafana dashboard in git (`monitoring/dashboard.json`): RED, replicas/HPA, restarts, node CPU/memory, DB health.
- Alerts: 5xx rate > 3 %, p95 > 500 ms, PostgresDown, pod restarts, disk > 85 %.
- Logging: Fluent Bit → CloudWatch Logs `/dv-amir-dzhiembayev-2188/k8s` (7-day retention), search by `request_id`.
- Docs: README (architecture, deploy from zero, rollback, troubleshooting), ADRs, cost estimate, this changelog.

## [v0.2.0] - 2026-12-10
### Added
- Nightly PostgreSQL backups to S3 (CronJob `29 4 * * *` UTC, 7-day S3 lifecycle), `ops/backup.sh`,
  tested `ops/restore.sh`.
- `ops/db-privileges-check.sh` (app_ro cannot INSERT, app_rw cannot DROP/CREATE).
- End-to-end password rotation (`ops/rotate-db-password.sh`), `ops/remote-run.sh` (ops through SSM, no SSH).

## [v0.1.0] - 2026-12-09
### Added
- Recipe book theme: `/api/recipes` with ingredients, cook time, servings and validation.
- Variant password policy: min length 15, symbol required (configurable), enforced in app, DB init and CI.
- CI security gates on every PR: gitleaks, Trivy image and IaC scans, pip-audit, password-policy check;
  protected `main` (PR + required checks, no force push).
- Terraform: VPC `10.75.0.0/16`, public/private subnets, NAT instance, security groups (80/443 only), IAM node role,
  ECR (immutable, scan on push), S3 backup bucket, SSM secret placeholders, CloudWatch log group, GitHub OIDC role.
- k3s cluster on 2 EC2 nodes bootstrapped by user data; access via SSM Session Manager (no SSH).
- Kubernetes: Deployment (2 replicas, probes, limits), Service, Ingress, HPA (60 %), PDB, PostgreSQL StatefulSet with
  roles `admin`/`app_rw`/`app_ro`, NetworkPolicy, secrets synced from SSM.
- CD: build → push to ECR (git SHA tag) → deploy via SSM; releases with approval; rollback workflow.
### Fixed
- OIDC trust policy accepts GitHub's immutable-ID subject format.

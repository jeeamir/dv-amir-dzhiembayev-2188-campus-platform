# 0002. Central logging: Fluent Bit to CloudWatch Logs

- Status: accepted
- Date: 2026-12-10

## Context
The variant requires `cloud-logging-fluentbit`. The app already writes one JSON line per request with a `request_id`.

## Decision
- Fluent Bit (Helm chart, DaemonSet on both nodes) tails `/var/log/containers/*.log`, enriches records with
  Kubernetes metadata and parses the JSON (`Merge_Log On`), so `request_id`, `status`, `duration_ms` become fields.
- Output: CloudWatch Logs group `/dv-amir-dzhiembayev-2188/k8s`, created by Terraform with **7-day retention**.
- Credentials: the node IAM role (instance metadata, hop limit 2), allowed only to write to this log group.

## Consequences
- + Logs survive pod and node loss; searchable with Logs Insights (`filter request_id = "..."`).
- + 7 days is enough to investigate recent incidents and keeps volume inside the CloudWatch free tier (5 GB).
- − Logs leave the cluster (small cost per GB); long-term history lives in Prometheus metrics, not in logs.

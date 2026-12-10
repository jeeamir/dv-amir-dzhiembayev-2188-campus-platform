# 0004. Database backups: nightly pg_dump to S3 with a 7-day lifecycle

- Status: accepted
- Date: 2026-12-10

## Context
Self-hosted PostgreSQL (managed RDS is not allowed). Variant: schedule `29 4 * * *` UTC, retention 7 days.
A restore must be tested.

## Decision
- Kubernetes **CronJob** (`timeZone: Etc/UTC`, `concurrencyPolicy: Forbid`): an init container runs
  `pg_dump -Fc` as the schema owner `admin`, a second container uploads the file to
  `s3://dv-amir-dzhiembayev-2188-db-backups/postgres/campus-<UTC timestamp>.dump` with the node IAM role.
- Retention by an **S3 lifecycle rule** (expire after 7 days), not by a cleanup script; the bucket is private,
  encrypted and versioned.
- `ops/backup.sh` runs the same job on demand; `ops/restore.sh` restores the latest (or a given) dump with
  `pg_restore --clean`.

## Consequences
- + Logical dumps are small, portable across PostgreSQL versions and easy to restore; tested restore
  (delete → restore → data is back).
- − Recovery point is up to 24 h (no WAL archiving / PITR); acceptable for this app, production would add WAL-G.

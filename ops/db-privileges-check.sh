#!/usr/bin/env bash
# Proves least privilege: app_ro cannot INSERT, app_rw cannot DROP TABLE,
# and both connect with their own passwords (scram-sha-256 over TCP).
# On the k3s server:   sudo ops/db-privileges-check.sh
set -euo pipefail

PREFIX="${PREFIX:-dv-amir-dzhiembayev-2188}"
NS="$PREFIX"
POD="$PREFIX-postgres-0"
KUBECTL="/usr/local/bin/k3s kubectl"

[ $# -eq 0 ] || { echo "usage: sudo $0" >&2; exit 2; }
[ "$(id -u)" -eq 0 ] || { echo "run as root (sudo)" >&2; exit 2; }

run_as() {  # run_as <role> <password-file-key> <sql>
  local role="$1" key="$2" sql="$3"
  echo "-- $role: $sql"
  $KUBECTL -n "$NS" exec "$POD" -- bash -c \
    "PGPASSWORD=\"\$(cat /run/secrets/db/$key)\" psql -h 127.0.0.1 -U $role -d campus -v ON_ERROR_STOP=1 -c \"$sql\"" \
    && echo "   => allowed" || echo "   => DENIED (expected for the forbidden cases)"
}

run_as app_ro db_ro_password "SELECT count(*) FROM recipes"
run_as app_ro db_ro_password "INSERT INTO recipes (title, description, ingredients, cook_time_minutes, servings, created_at) VALUES ('x','','',0,1,now())"
run_as app_rw db_password "SELECT count(*) FROM recipes"
run_as app_rw db_password "DROP TABLE recipes"
run_as app_rw db_password "CREATE TABLE hack (id int)"

echo "-- roles and password hashing"
$KUBECTL -n "$NS" exec "$POD" -- psql -U postgres -d campus -c \
  "SELECT rolname, rolsuper, rolcreaterole, left(rolpassword, 13) AS hash FROM pg_authid WHERE rolname IN ('admin','app_rw','app_ro')"

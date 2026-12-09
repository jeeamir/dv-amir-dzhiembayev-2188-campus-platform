#!/usr/bin/env bash
# Checks the app from outside: /healthz (process alive) and /readyz (DB reachable).
#   ops/healthcheck.sh http://52.62.131.150        exit 0 = healthy, 1 = unhealthy
set -euo pipefail

URL="${1:-}"
if [ -z "$URL" ]; then echo "usage: $0 <base-url>   e.g. $0 http://52.62.131.150" >&2; exit 2; fi

fail=0
for path in /healthz /readyz; do
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$URL$path" || true)"
  if [ "$code" = "200" ]; then
    echo "OK    $path ($code)"
  else
    echo "FAIL  $path (${code:-no answer})" >&2
    fail=1
  fi
done
exit "$fail"

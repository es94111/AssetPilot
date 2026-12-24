#!/usr/bin/env bash
# Tune the disposable PostgreSQL service container of the Go test job.
# Packages run in parallel and each concurrency test opens 22 connections, so
# the default limit of 100 is not enough. The data is thrown away afterwards,
# so nothing has to wait for the disk.
# Usage: tune-test-postgres.sh CONTAINER
set -euo pipefail

container="$1"
query() { docker exec "$container" psql -X -h 127.0.0.1 -U assetpilot -d assetpilot_go_test "$@"; }

query -c 'ALTER SYSTEM SET max_connections = 300' -c 'ALTER SYSTEM SET fsync = off' \
  -c 'ALTER SYSTEM SET synchronous_commit = off' -c 'ALTER SYSTEM SET full_page_writes = off'
docker restart "$container"
for _ in {1..60}; do
  if [[ "$(query -Atc 'SHOW max_connections' 2>/dev/null)" == 300 ]]; then exit 0; fi
  sleep 0.5
done
docker logs --tail 50 "$container"
exit 1

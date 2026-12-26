#!/usr/bin/env bash
# Start a disposable PostgreSQL on 127.0.0.1:5432 with user and password "assetpilot".
# A script instead of "services:", because GitHub gives up on the whole job when Docker Hub refuses
# the pull, and a service cannot be given PostgreSQL settings without restarting it.
#
# Packages run in parallel and each concurrency test opens 22 connections, so the default limit of
# 100 is not enough. The data is thrown away afterwards, so nothing has to wait for the disk.
#
# Usage: start-test-postgres.sh IMAGE DATABASE
set -euo pipefail

image="${1:?usage: start-test-postgres.sh IMAGE DATABASE}"
database="${2:?usage: start-test-postgres.sh IMAGE DATABASE}"
name=assetpilot-test-postgres

bash "$(dirname -- "${BASH_SOURCE[0]}")/pull-image.sh" "$image"
docker run --detach --name "$name" --publish 127.0.0.1:5432:5432 \
  --env POSTGRES_DB="$database" --env POSTGRES_USER=assetpilot --env POSTGRES_PASSWORD=assetpilot \
  "$image" -c max_connections=300 -c fsync=off -c synchronous_commit=off -c full_page_writes=off >/dev/null
# 初始化時的暫時伺服器只接受 socket 連線，所以用 TCP 確認。
for _ in {1..120}; do
  if docker exec "$name" psql -X -h 127.0.0.1 -U assetpilot -d "$database" -c 'SELECT 1' >/dev/null 2>&1; then exit 0; fi
  sleep 0.5
done
docker logs --tail 50 "$name"
exit 1

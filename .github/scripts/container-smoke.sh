#!/usr/bin/env bash
set -euo pipefail

image="${1:?usage: container-smoke.sh IMAGE PLATFORM}"
platform="${2:?set the expected linux/amd64 or linux/arm64 platform}"
name="assetpilot-smoke-$$"
network="$name"
db="$name-db"
app="$name-app"
password="$(openssl rand -hex 24)"
response_file="$(mktemp)"
script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

cleanup() {
  local result=$?
  if (( result != 0 )); then
    docker logs "$app" 2>/dev/null || true
  fi
  docker container rm --force --volumes "$app" "$db" >/dev/null 2>&1 || true
  docker network rm "$network" >/dev/null 2>&1 || true
}
trap cleanup EXIT

test "$(docker image inspect --format '{{.Os}}/{{.Architecture}} {{.Config.User}} {{.Config.StopSignal}}' "$image")" = "$platform 1001:1001 SIGTERM"
docker network create "$network" >/dev/null
docker run --detach --name "$db" --network "$network" --network-alias postgres \
  --env POSTGRES_DB=assetpilot --env POSTGRES_USER=assetpilot --env "POSTGRES_PASSWORD=$password" \
  'postgres:17-alpine@sha256:f9cf3e1f0066f0eb0c48707d864f0ac5941e9ff454a072077d97a4d278d07d73' >/dev/null

for (( attempt = 0; attempt < 45; attempt++ )); do
  if docker exec "$db" pg_isready -h 127.0.0.1 -U assetpilot -d assetpilot >/dev/null; then
    break
  fi
  sleep 1
done
docker exec "$db" pg_isready -h 127.0.0.1 -U assetpilot -d assetpilot >/dev/null

docker create --name "$app" --platform "$platform" --network "$network" \
  --publish '127.0.0.1::3000' \
  --env "DATABASE_URL=postgresql://assetpilot:$password@postgres:5432/assetpilot" \
  --env ALLOWED_ORIGINS=http://localhost:3000 \
  --env "SETUP_BOOTSTRAP_TOKEN=$(openssl rand -hex 24)" \
  --env NODE_OPTIONS=--import=/tmp/container-smoke-preload.mjs "$image" >/dev/null
docker cp "$script_dir/container-smoke-preload.mjs" "$app:/tmp/container-smoke-preload.mjs"
docker start "$app" >/dev/null
url="http://$(docker port "$app" 3000/tcp)"

for (( attempt = 0; attempt < 90; attempt++ )); do
  if curl --fail --silent --max-time 2 "$url/api/health" >/dev/null; then
    break
  fi
  if [[ "$(docker inspect --format '{{.State.Running}}' "$app")" == false ]]; then
    break
  fi
  sleep 1
done
curl --fail --silent --show-error "$url/api/health" >/dev/null
docker exec "$db" psql -v ON_ERROR_STOP=1 -U assetpilot -d assetpilot \
  -c 'SELECT count(*) FROM transactions;' >/dev/null
docker exec "$app" restic version | grep -F 'restic 0.20.0'
docker exec "$app" pg_dump --version | grep -F 'pg_dump (PostgreSQL) 17.'
docker exec "$app" pg_restore --version | grep -F 'pg_restore (PostgreSQL) 17.'
docker exec "$app" node -e '
  const assert = require("node:assert/strict");
  const fs = require("node:fs");
  assert.equal(process.getuid(), 1001);
  assert.equal(process.getgid(), 1001);
  assert.equal(fs.statSync("/app/server.js").uid, 0);
  for (const path of ["/app/data", "/app/data/SSL/Origin Certificates", "/app/build/cache", "/app/uploads"]) {
    fs.accessSync(path, fs.constants.W_OK);
  }
  for (const path of ["/bin/sh", "/usr/bin/apt-get", "/usr/local/bin/npm", "/usr/local/bin/yarn", "/app/tools"]) {
    assert.equal(fs.existsSync(path), false, path);
  }
  assert.ok(require("/app/changelog.json").currentVersion);
  assert.ok(require("web-push").generateVAPIDKeys().publicKey);
  const sharp = require("sharp");
  sharp({ create: { width: 1, height: 1, channels: 3, background: "white" } })
    .png().toBuffer().then((png) => sharp(png).metadata())
    .then(({ width }) => assert.equal(width, 1))
    .catch((error) => { console.error(error); process.exitCode = 1; });
'

curl --fail --silent --show-error --no-buffer --max-time 30 \
  "$url/__assetpilot_smoke_shutdown" > "$response_file" &
request_pid=$!
for (( attempt = 0; attempt < 50; attempt++ )); do
  if [[ "$(head -n 1 "$response_file")" == started ]]; then
    break
  fi
  sleep 0.1
done
[[ "$(cat "$response_file")" == started ]]
docker stop --time 30 "$app" >/dev/null
wait "$request_pid"
[[ "$(cat "$response_file")" == $'started\ncompleted' ]]
exit_code="$(docker inspect --format '{{.State.ExitCode}}' "$app")"
[[ "$exit_code" == 0 || "$exit_code" == 143 ]]
printf '%s\n' "$platform passed PostgreSQL, Sharp, Web Push, UID/GID, and in-flight SIGTERM checks"

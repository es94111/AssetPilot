#!/usr/bin/env bash
# Start a registry that listens only on 127.0.0.1:5000, so candidate images
# never leave the runner before they are scanned and smoke-tested.
set -euo pipefail

name="${1:-assetpilot-candidate-registry}"
docker run --detach --name "$name" --publish 127.0.0.1:5000:5000 \
  registry:3@sha256:82f6ff4a7f982960c8aa51617fea3aabc485df6e55cce80d22deb1de36f1bc3c >/dev/null
if ! curl --fail --silent --show-error --retry 20 --retry-all-errors --retry-delay 1 \
  --max-time 3 http://localhost:5000/v2/ >/dev/null; then
  docker logs "$name"
  exit 1
fi

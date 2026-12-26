#!/usr/bin/env bash
# Pull images before they are needed, and keep going when Docker Hub refuses.
# After the first failure Docker also asks a public mirror. Every image here is pinned by digest and
# Docker checks it, so the mirror cannot serve anything else.
#
# Usage: pull-image.sh IMAGE...
set -euo pipefail

use_mirror() {
  local config=/etc/docker/daemon.json merged
  merged="$(mktemp)"
  { sudo cat "$config" 2>/dev/null || echo '{}'; } | jq '."registry-mirrors" = ["https://mirror.gcr.io"]' > "$merged"
  sudo install -D -m 0644 "$merged" "$config"
  rm -f "$merged"
  sudo systemctl reload docker # this setting is applied without a restart
}

[[ $# -gt 0 ]] || { echo 'usage: pull-image.sh IMAGE...' >&2; exit 2; }
for image in "$@"; do
  [[ "$image" == *@sha256:* ]] || { echo "::error::$image is not pinned by digest"; exit 1; }
  for attempt in 1 2 3 4; do
    if docker pull --quiet "$image"; then break; fi
    if [[ "$attempt" == 4 ]]; then
      echo "::error::Could not pull $image"
      exit 1
    fi
    echo "Pull $attempt of $image failed"
    if [[ "$attempt" == 1 ]]; then use_mirror; fi
    sleep $((attempt * 5))
  done
done

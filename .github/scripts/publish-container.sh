#!/usr/bin/env bash
set -euo pipefail

source_image="${1:?usage: publish-container.sh SOURCE_IMAGE_TAGGED_BY_DIGEST}"
expected_digest="${source_image##*@}"
[[ "$source_image" == localhost:5000/assetpilot@* ]]
[[ "$expected_digest" =~ ^sha256:[0-9a-f]{64}$ ]]
auth_file="${DOCKER_CONFIG:-$HOME/.docker}/config.json"

promoted=false
while IFS= read -r tag; do
  if [[ -z "$tag" ]]; then
    continue
  fi
  skopeo copy --all --preserve-digests --src-tls-verify=false --dest-authfile "$auth_file" \
    "docker://$source_image" "docker://$tag"
  actual_digest="sha256:$(skopeo inspect --authfile "$auth_file" --raw "docker://$tag" | sha256sum | cut -d ' ' -f 1)"
  if [[ "$actual_digest" != "$expected_digest" ]]; then
    printf 'Digest mismatch for %s: expected %s, found %s\n' "$tag" "$expected_digest" "$actual_digest" >&2
    exit 1
  fi
  printf 'Verified %s at %s\n' "$tag" "$actual_digest"
  promoted=true
done
if [[ "$promoted" != true ]]; then
  printf '%s\n' 'No image tags were supplied for promotion.' >&2
  exit 1
fi

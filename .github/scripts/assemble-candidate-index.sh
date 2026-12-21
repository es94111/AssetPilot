#!/usr/bin/env bash
# Join the natively built, already scanned platform candidates into one OCI
# index inside a loopback-only registry, then prove that the index holds
# exactly the scanned amd64 and arm64 manifests and nothing else.
#
# usage: assemble-candidate-index.sh ARTIFACT_DIR
#   ARTIFACT_DIR holds amd64.tar, amd64.json, arm64.tar and arm64.json, as the
#   verify-container action exports them.
# Prints the verified reference, localhost:5000/assetpilot@sha256:..., on stdout.
set -euo pipefail

dir="${1:?usage: assemble-candidate-index.sh ARTIFACT_DIR}"
registry=http://localhost:5000/v2/assetpilot
index_type=application/vnd.oci.image.index.v1+json
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT

curl --fail --silent --max-time 3 http://localhost:5000/v2/ >/dev/null || {
  printf '%s\n' 'Start the loopback registry first (loopback-registry.sh).' >&2
  exit 1
}

fetch_index() {
  curl --fail --silent --show-error --header "Accept: $index_type" "$registry/manifests/$1"
}

for arch in amd64 arm64; do
  meta="$dir/$arch.json"
  jq -e --arg arch "$arch" '
    .arch == $arch
    and (.index | test("^sha256:[0-9a-f]{64}$"))
    and (.manifest | test("^sha256:[0-9a-f]{64}$"))
  ' "$meta" >/dev/null || {
    printf 'Invalid candidate metadata in %s\n' "$meta" >&2
    exit 1
  }
  index_digest="$(jq -r .index "$meta")"
  skopeo copy --quiet --all --preserve-digests --dest-tls-verify=false \
    "oci-archive:$dir/$arch.tar" "docker://localhost:5000/assetpilot:candidate-$arch" >&2
  fetch_index "$index_digest" > "$work/$arch.json"
  test "sha256:$(sha256sum "$work/$arch.json" | cut -d ' ' -f 1)" = "$index_digest"
done

# Keep every descriptor of both single-platform indexes: the image manifest
# and its provenance attestation, whose annotation still names that manifest.
jq -cn --arg type "$index_type" \
  --slurpfile amd64 "$work/amd64.json" --slurpfile arm64 "$work/arm64.json" \
  '{schemaVersion: 2, mediaType: $type, manifests: ($amd64[0].manifests + $arm64[0].manifests)}' \
  > "$work/index.json"
digest="sha256:$(sha256sum "$work/index.json" | cut -d ' ' -f 1)"
curl --fail --silent --show-error --request PUT \
  --header "Content-Type: $index_type" --data-binary "@$work/index.json" \
  "$registry/manifests/candidate" >/dev/null

fetch_index "$digest" > "$work/stored.json"
cmp --silent "$work/index.json" "$work/stored.json"
jq -e \
  --arg amd64 "$(jq -r .manifest "$dir/amd64.json")" \
  --arg arm64 "$(jq -r .manifest "$dir/arm64.json")" '
  [.manifests[] | select(.platform.os == "linux")] as $images
  | ($images | length) == 2
    and ([$images[] | select(.platform.architecture == "amd64") | .digest] == [$amd64])
    and ([$images[] | select(.platform.architecture == "arm64") | .digest] == [$arm64])
    and ([.manifests[] | select(.platform.os != "linux")
          | .annotations["vnd.docker.reference.digest"]] | sort) == ([$amd64, $arm64] | sort)
' "$work/stored.json" >/dev/null || {
  printf '%s\n' 'The assembled index does not hold exactly the scanned platform manifests.' >&2
  jq . "$work/stored.json" >&2
  exit 1
}

printf 'localhost:5000/assetpilot@%s\n' "$digest"

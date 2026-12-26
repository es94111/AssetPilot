#!/usr/bin/env bash
# Print the Go packages of one half of the test suite, one per line.
# The first half is the list below, slowest first: about half of the total test time. The second half is everything
# else, so a new package is always tested without touching this file.
#
# Usage: go-test-shard.sh 1|2
set -euo pipefail

first=(
  internal/routes internal/backup internal/imports internal/dividends internal/stocks/stockapi
  cmd/assetpilot-mcp
)

shard="${1:?usage: go-test-shard.sh 1|2}"
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../server"
all="$(go list ./...)"
module="$(go list -m)"
listed="$(printf "$module/%s\n" "${first[@]}")"
# 改名或刪掉的套件要從清單拿掉，兩份的時間才會繼續接近。
gone="$(grep -vxFf <(printf '%s\n' "$all") <<< "$listed" || true)"
if [[ -n "$gone" ]]; then
  echo "::error::go-test-shard.sh lists packages that do not exist: ${gone//$'\n'/ }" >&2
  exit 1
fi
case "$shard" in
  1) printf '%s\n' "$listed" ;;
  2) grep -vxFf <(printf '%s\n' "$listed") <<< "$all" ;;
  *) echo 'usage: go-test-shard.sh 1|2' >&2; exit 2 ;;
esac

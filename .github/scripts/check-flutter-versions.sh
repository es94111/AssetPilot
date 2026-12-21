#!/usr/bin/env bash
# Each platform ships with one Flutter version. The PR matrix in ci.yml must
# test exactly the versions the release workflows build with:
#   Android: android-apk.yml, mobsf.yml   iOS: ios-build.yml (and Xcode Cloud)
set -euo pipefail

cd "$(git rev-parse --show-toplevel)/.github/workflows"

env_version() {
  sed -nE 's/^  FLUTTER_VERSION: ([0-9.]+)$/\1/p' "$1"
}
matrix_version() {
  awk -v platform="$1" '
    $0 ~ "- platform: " platform "$" { found = 1; next }
    found && /flutter:/ { print $2; exit }
  ' ci.yml
}

status=0
check() {
  local platform="$1" expected actual file
  expected="$(matrix_version "$platform")"
  [[ "$expected" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
    printf '::error file=.github/workflows/ci.yml::No Flutter version for %s in the matrix\n' "$platform"
    status=1
    return
  }
  shift
  for file in "$@"; do
    actual="$(env_version "$file")"
    if [[ "$actual" != "$expected" ]]; then
      printf '::error file=.github/workflows/%s::FLUTTER_VERSION %s differs from the ci.yml %s matrix entry (%s)\n' \
        "$file" "${actual:-missing}" "$platform" "$expected"
      status=1
    fi
  done
  printf '%s: Flutter %s\n' "$platform" "$expected"
}

check Android android-apk.yml mobsf.yml
check iOS ios-build.yml
exit "$status"

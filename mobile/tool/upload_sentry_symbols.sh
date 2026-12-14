#!/usr/bin/env bash
# Run from mobile/ after building the release with the platform-specific split
# debug info directory documented in the Android workflow and iOS checklist.
set -euo pipefail

if [[ "$#" -ne 3 ]] ||
   [[ "$1" != android && "$1" != ios ]] ||
   [[ ! "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
   [[ ! "$3" =~ ^[0-9]+$ ]] ||
   [[ ! -f pubspec.yaml ]]; then
  echo "Usage (from mobile/): $0 <android|ios> <X.Y.Z> <build-number>" >&2
  exit 2
fi

if [[ -z "${SENTRY_AUTH_TOKEN:-}" ]]; then
  echo "SENTRY_AUTH_TOKEN is not set; skipping Sentry symbol upload."
  exit 0
fi

# Use the mobile project even when invoked from Web release tooling.
export SENTRY_URL="https://sentry.io/"
export SENTRY_ORG="shao-wq"
export SENTRY_PROJECT="assetpilot-app"
export SENTRY_RELEASE="com.assetpilot.assetpilot@$2+$3"
export SENTRY_DIST="$3"
unset SENTRY_PROPERTIES

exec python3 "$(dirname "$0")/upload_sentry_symbols.py" "$@"

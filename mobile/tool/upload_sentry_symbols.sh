#!/usr/bin/env bash
# Upload Flutter debug symbols to the mobile Sentry project.
#
# Usage:
#   SENTRY_AUTH_TOKEN=... tool/upload_sentry_symbols.sh android 6.17.0 123
#   SENTRY_AUTH_TOKEN=... tool/upload_sentry_symbols.sh ios 6.17.0 123
#
# Run from mobile/ after a release build that used:
#   --build-name=<version> --build-number=<build>
#   --split-debug-info=build/debug-info
#
# The token is read only from the environment. When it is absent this script
# exits successfully without uploading, so forks and local builds do not fail.
# The organization/project are intentionally fixed to the mobile project;
# repository variables for the Web project (assetpilot-web) must not be used.
set -euo pipefail

platform="${1:-}"
version="${2:-}"
build_number="${3:-}"

if [[ "$platform" != "android" && "$platform" != "ios" ]]; then
  echo "Usage: $0 <android|ios> <version> <build-number>" >&2
  exit 2
fi
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Version must use X.Y.Z format: $version" >&2
  exit 2
fi
if [[ ! "$build_number" =~ ^[0-9]+$ ]]; then
  echo "Build number must be numeric: $build_number" >&2
  exit 2
fi
if [[ ! -f pubspec.yaml ]]; then
  echo "Run this script from the mobile/ directory." >&2
  exit 2
fi

if [[ -z "${SENTRY_AUTH_TOKEN:-}" ]]; then
  echo "SENTRY_AUTH_TOKEN is not set; skipping Sentry symbol upload."
  exit 0
fi

# Dart symbols are produced by --split-debug-info. Fail before publishing if
# the release build forgot that flag; otherwise Sentry would receive native
# symbols but Dart frames would remain without file/line information.
if ! find build/debug-info -type f -name '*.symbols' -print -quit 2>/dev/null | grep -q .; then
  echo "No Dart symbol files found under build/debug-info." >&2
  echo "Rebuild with --split-debug-info=build/debug-info." >&2
  exit 1
fi

if [[ "$platform" == "android" ]]; then
  mapping="build/app/outputs/mapping/release/mapping.txt"
  if [[ ! -s "$mapping" ]]; then
    echo "Android R8 mapping not found: $mapping" >&2
    echo "Confirm the release build type has minification enabled." >&2
    exit 1
  fi
else
  # `flutter build ipa` places the signed archive under build/ios/archive.
  # The Dart plugin searches that directory for dSYM bundles.
  if ! find build/ios/archive -type d -name '*.dSYM' -print -quit 2>/dev/null | grep -q .; then
    echo "No iOS dSYM bundles found under build/ios/archive." >&2
    echo "Build the signed IPA/archive first, then rerun this script." >&2
    exit 1
  fi
fi

# Match the SDK's automatic release/dist values exactly:
#   release = com.assetpilot.assetpilot@<version>+<build>
#   dist    = <build>
# Environment variables take precedence in sentry_dart_plugin, so set every
# value explicitly here. In particular, never inherit SENTRY_PROJECT from a
# Web build environment.
export SENTRY_ORG="shao-wq"
export SENTRY_PROJECT="assetpilot-app"
export SENTRY_RELEASE="com.assetpilot.assetpilot@${version}+${build_number}"
export SENTRY_DIST="$build_number"
unset SENTRY_PROGUARD_UUID
unset SENTRY_URL

echo "Uploading $platform debug symbols for $SENTRY_RELEASE to $SENTRY_ORG/$SENTRY_PROJECT"

# sentry_dart_plugin treats the R8 mapping upload as best-effort: a failed
# mapping upload only logs a warning and the plugin still exits 0. Capture
# the output and verify the outcome explicitly so a release without its
# mapping cannot proceed to publication.
log_file="$(mktemp)"
trap 'rm -f "$log_file"' EXIT
set +e
flutter pub run sentry_dart_plugin 2>&1 | tee "$log_file"
plugin_status=${PIPESTATUS[0]}
set -e
if [[ "$plugin_status" -ne 0 ]]; then
  exit "$plugin_status"
fi
if grep -q 'Debug symbols skipped' "$log_file"; then
  echo "Sentry debug symbol upload was skipped; refusing to continue." >&2
  exit 1
fi
if [[ "$platform" == "android" ]]; then
  if grep -qE 'Continuing release without this ProGuard mapping|ProGuard mapping skipped' "$log_file"; then
    echo "Android R8 mapping upload did not succeed; refusing to continue." >&2
    exit 1
  fi
  if ! grep -qE 'ProGuard mapping \(.*mapping\.txt\): (uploaded|already on the server|completed)\.' "$log_file"; then
    echo "No successful Android R8 mapping upload in plugin output." >&2
    exit 1
  fi
fi

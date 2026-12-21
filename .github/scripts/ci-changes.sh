#!/usr/bin/env bash
# Decide which CI jobs a change needs. Reads the changed paths, one per line,
# on stdin and writes web=, mobile= and pipeline= (true/false) on stdout.
#
#   web       Next.js app, its tests, the container that ships it, and E2E.
#   mobile    Flutter analyze/test and the shared i18n generated-output check.
#   pipeline  The container build and release path itself: also export both
#             platforms and prove they assemble into the release index.
#
# Pass --all to run everything (pushes, manual runs, CI changes).
set -euo pipefail

web=false
mobile=false
pipeline=false

if [[ "${1:-}" == --all ]]; then
  web=true
  mobile=true
  pipeline=true
else
  while IFS= read -r file; do
    [[ -n "$file" ]] || continue
    case "$file" in
      # CI itself changed: run every job so the change proves itself.
      .github/workflows/ci.yml | .github/workflows/container-candidate.yml | \
        .github/actions/* | .github/scripts/ci-changes.sh)
        web=true mobile=true pipeline=true
        continue
        ;;
    esac
    case "$file" in
      Dockerfile | .dockerignore | .github/workflows/docker-publish.yml | \
        .github/scripts/container-* | .github/scripts/loopback-registry.sh | \
        .github/scripts/assemble-candidate-index.sh | .github/scripts/publish-container.sh)
        pipeline=true
        ;;
    esac
    case "$file" in
      mobile/* | shared/i18n/* | lib/i18n/* | tools/generate-shared-i18n.mjs | \
        tools/check-i18n-parity.ts | package.json | .github/scripts/check-flutter-trkeys.mjs)
        mobile=true
        ;;
    esac
    case "$file" in
      # Documentation, the Flutter app and other workflows (linted on their
      # own) do not touch the web app or its image.
      *.md | docs/* | LICENSE | .github/ISSUE_TEMPLATE/* | mobile/* | .github/workflows/*) ;;
      *) web=true ;;
    esac
  done
fi

# The image ships the web app: a pipeline change must also build and test it.
if [[ "$pipeline" == true ]]; then
  web=true
fi

printf 'web=%s\nmobile=%s\npipeline=%s\n' "$web" "$mobile" "$pipeline"

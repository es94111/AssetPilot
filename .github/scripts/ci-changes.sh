#!/usr/bin/env bash
# Decide which CI jobs a change needs. Reads the changed paths, one per line,
# on stdin and writes web=, app=, mobile=, server= and pipeline= (true/false) on stdout.
#
#   web       Typecheck and npm test. Some of those tests read files under
#             mobile/ (universal links, i18n), so Flutter changes run them too.
#   app       What ships in the image: E2E and the container build and scan.
#   mobile    Flutter analyze/test and the shared i18n generated-output check.
#   server    Go tests, including the comparison with the frozen Node reference.
#   pipeline  The container build and release path itself: also export both
#             platforms and prove they assemble into the release index.
#
# Pass --all to run everything (pushes, manual runs, CI changes).
# Feed it `git diff --no-renames`, so a moved file shows its old path too.
set -euo pipefail

web=false
app=false
mobile=false
pipeline=false
server=false

if [[ "${1:-}" == --all ]]; then
  web=true
  app=true
  mobile=true
  pipeline=true
  server=true
else
  while IFS= read -r file; do
    [[ -n "$file" ]] || continue
    case "$file" in
      # CI itself changed: run every job so the change proves itself.
      .github/workflows/ci.yml | .github/workflows/container-candidate.yml | \
        .github/actions/* | .github/scripts/ci-changes.sh)
        web=true app=true mobile=true pipeline=true server=true
        continue
        ;;
      # Workflows that build the app with a pinned Flutter version: prove that
      # version in the Flutter matrix (which also builds Android).
      .github/workflows/android-apk.yml | .github/workflows/mobsf.yml | \
        .github/workflows/ios-build.yml | .github/scripts/check-flutter-versions.sh)
        mobile=true
        ;;
      # Documentation, other workflows and repository settings: the
      # Workflow lint job, which always runs, is enough.
      *.md | docs/* | LICENSE | .github/ISSUE_TEMPLATE/* | .github/workflows/* | \
        .github/actionlint.yaml | .github/zizmor.yml | .github/dependabot.yml)
        ;;
      .github/scripts/check-flutter-trkeys.mjs)
        mobile=true
        ;;
      mobile/*)
        mobile=true web=true
        ;;
      # 介面文字、設計數值與兩端共用的測試例子，App 也用同一份。
      shared/* | tools/generate-shared-i18n.mjs | tools/generate-design-tokens.mjs | tools/i18n-usage.mjs)
        web=true app=true mobile=true
        ;;
      server/*)
        app=true
        ;;
      *)
        web=true app=true
        ;;
    esac
    case "$file" in
      server/* | Dockerfile | .dockerignore | public/* | lib/apiIntegrationUi.ts | tools/ledger_contract.py | docs/api-index.md | \
        .github/scripts/start-test-postgres.sh | .github/scripts/go-test-shard.sh | .github/scripts/pull-image.sh | tools/node-reference.mjs | changelog.json | asset_openapi.yaml | \
        lib/external-apis.json | shared/repayment-allocation/cases.json | shared/design/category-cases.json)
        server=true
        ;;
      # TestAppCallsAreServed: every API the app calls must exist on the server.
      mobile/test/* | mobile/integration_test/*) ;;
      mobile/*.dart | mobile/*.kt | mobile/*.swift)
        server=true
        ;;
    esac
    case "$file" in
      Dockerfile | .dockerignore | .github/workflows/docker-publish.yml | \
        .github/scripts/container-* | .github/scripts/loopback-registry.sh | .github/scripts/pull-image.sh | \
        .github/scripts/assemble-candidate-index.sh | .github/scripts/publish-container.sh)
        pipeline=true
        ;;
    esac
    case "$file" in
      shared/i18n/* | lib/i18n/* | tools/generate-shared-i18n.mjs | \
        tools/check-i18n-parity.ts | package.json)
        mobile=true
        ;;
    esac
  done
fi

# The image ships the web app: a pipeline change must also build and test it.
if [[ "$pipeline" == true ]]; then
  web=true
  app=true
fi

printf 'web=%s\napp=%s\nmobile=%s\npipeline=%s\n' "$web" "$app" "$mobile" "$pipeline"
printf 'server=%s\n' "$server"

#!/bin/sh
set -eu

repository=${CI_PRIMARY_REPOSITORY_PATH:?}
flutter_sdk=${CI_WORKSPACE_PATH:?}/assetpilot-flutter
flutter_version=3.47.9

if [ ! -d "$flutter_sdk/.git" ]; then
  git clone --quiet --depth 1 --branch "$flutter_version" \
    https://github.com/flutter/flutter.git "$flutter_sdk"
fi

export FLUTTER_SUPPRESS_ANALYTICS=true
flutter="$flutter_sdk/bin/flutter"
version=$(/usr/bin/plutil -extract version raw -o - "$repository/package.json")
build_number=$(TZ=Asia/Taipei date +%Y%m%d%H%M)
cd "$repository/mobile"

"$flutter" precache --ios
"$flutter" pub get --enforce-lockfile
# Generate the Xcode settings. Xcode Cloud performs the signed archive itself.
"$flutter" build ios --release --config-only --no-codesign --no-pub \
  --build-name="$version" --build-number="$build_number" \
  --split-debug-info="$PWD/build/debug-info/ios/$version+$build_number"

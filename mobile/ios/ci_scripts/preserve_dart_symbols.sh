#!/bin/sh
set -eu

# Keep the matching Dart symbols with the archive, outside the signed app bundle.
archive=${ARCHIVE_PATH:?}
version=${FLUTTER_BUILD_NAME:?}
build_number=${FLUTTER_BUILD_NUMBER:?}
symbols="$SRCROOT/../build/debug-info/ios/$version+$build_number/app.ios-arm64.symbols"
test -s "$symbols"
test -f "$archive/Info.plist"
mkdir -p "$archive/DartSymbols"
cp "$symbols" "$archive/DartSymbols/"

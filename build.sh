#!/usr/bin/env bash
# Builds "build/Claude Usage Bar.app" for this Mac. Needs the Xcode command line tools.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Claude Usage Bar.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS"

swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
    Sources/Core/*.swift Sources/App/*.swift -o "$APP/Contents/MacOS/ClaudeUsageBar"
cp Resources/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Resources/*.png "$APP/Contents/Resources/"
codesign --force --sign - "$APP"   # ad-hoc signature, enough to run locally

echo "Built: $APP"
echo "Run it with:  open \"$APP\""

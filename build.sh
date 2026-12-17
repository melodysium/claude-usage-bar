#!/usr/bin/env bash
# Builds "build/Claude Usage Bar.app". Needs the Xcode command line tools.
#
#   ./build.sh              build for this Mac's architecture
#   ./build.sh --universal  build one app that runs on Apple Silicon and Intel
#   ./build.sh --zip        also write build/Claude-Usage-Bar-<version>-macos-<arch>.zip and its .sha256
#                           (combine with --universal for a release; the zip is what gets attached to a release)
#
# Every run starts by deleting build/, including an earlier zip: copy a release zip out before building again.
set -euo pipefail
cd "$(dirname "$0")"

UNIVERSAL=0
ZIP=0
for arg in "$@"; do
    case "$arg" in
        --universal) UNIVERSAL=1 ;;
        --zip) ZIP=1 ;;
        *) echo "Unknown option: $arg (use --universal and/or --zip)" >&2; exit 2 ;;
    esac
done

APP="build/Claude Usage Bar.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS"

if [[ $UNIVERSAL == 1 ]]; then
    ARCHS=(arm64 x86_64)
    LABEL=universal
else
    ARCHS=("$(uname -m)")
    LABEL="${ARCHS[0]}"
fi

BINARIES=()
for arch in "${ARCHS[@]}"; do
    swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" \
        Sources/Core/*.swift Sources/App/*.swift -o "build/ClaudeUsageBar-$arch"
    BINARIES+=("build/ClaudeUsageBar-$arch")
done
if [[ ${#BINARIES[@]} -gt 1 ]]; then
    lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/ClaudeUsageBar"
else
    cp "${BINARIES[0]}" "$APP/Contents/MacOS/ClaudeUsageBar"
fi
rm -f "${BINARIES[@]}"

cp Resources/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Resources/*.png "$APP/Contents/Resources/"
codesign --force --sign - "$APP"   # ad-hoc signature, enough to run locally

echo "Built ($LABEL): $APP"

if [[ $ZIP == 1 ]]; then
    VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
    ZIPFILE="Claude-Usage-Bar-$VERSION-macos-$LABEL.zip"
    # ditto is the macOS archiver that keeps a bundle intact (signature, symlinks, extended attributes).
    ditto -c -k --keepParent "$APP" "build/$ZIPFILE"
    (cd build && shasum -a 256 "$ZIPFILE" > "$ZIPFILE.sha256")
    echo "Packaged: build/$ZIPFILE (checksum in build/$ZIPFILE.sha256)"
fi

echo "Run it with:  open \"$APP\""

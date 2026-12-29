#!/usr/bin/env bash
# Build Nib.app from the SPM package.
#
#   ./build.sh                 # debug build, ad-hoc signed
#   ./build.sh --release       # release build (what you want to install)
#   SIGN_IDENTITY="Developer ID Application: …" ./build.sh --release
#
# Output: build/Nib.app
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="debug"
if [[ "${1:-}" == "--release" ]]; then
    CONFIG="release"
fi

swift build -c "$CONFIG"

BIN="$(swift build -c "$CONFIG" --show-bin-path)/Nib"
APP="build/Nib.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/Nib"
cp Info.plist "$APP/Contents/Info.plist"

# Ad-hoc sign by default so the app runs locally; pass SIGN_IDENTITY for
# Developer ID distribution (then also add hardened runtime + notarization).
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi

echo "built: $APP ($CONFIG, signed with: $SIGN_IDENTITY)"

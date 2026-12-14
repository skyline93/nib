#!/usr/bin/env bash
# Build NetStatus.app from the SPM package.
#
#   ./build.sh                     # debug build, ad-hoc signed
#   ./build.sh --release           # release build
#   SIGN_IDENTITY="Developer ID Application: …" ./build.sh --release
#
# Output: build/NetStatus.app
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="debug"
if [[ "${1:-}" == "--release" ]]; then
    CONFIG="release"
fi

swift build -c "$CONFIG"

BIN="$(swift build -c "$CONFIG" --show-bin-path)/NetStatus"
APP="build/NetStatus.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/NetStatus"
cp Info.plist "$APP/Contents/Info.plist"

# Ad-hoc sign by default so the app runs locally; pass SIGN_IDENTITY for
# Developer ID distribution (then also add hardened runtime + notarization,
# see PLAN.md §8).
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi

echo "built: $APP ($CONFIG, signed with: $SIGN_IDENTITY)"

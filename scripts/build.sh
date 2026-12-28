#!/bin/bash
# Builds build.noindex/PhotoMotion.app (ad-hoc signed by default, like a
# Perglasses dev build without .sign-id).
#   scripts/build.sh                       ad-hoc signed
#   SIGN_ID="Developer ID Application: …" scripts/build.sh
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="PhotoMotion"
APP="build.noindex/$APP_NAME.app"

if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

# Link with the active SDK so macOS 26 / Liquid Glass styling is enabled.
SDK_FLAGS=()
SDK_VER=""
if SDK_VER=$(xcrun --show-sdk-version 2>/dev/null) && [[ -n "$SDK_VER" ]]; then
  SDK_FLAGS=(-Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$SDK_VER")
fi
swift build -c release --product PhotoMotion ${SDK_FLAGS[@]+"${SDK_FLAGS[@]}"}
BIN_DIR="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/PhotoMotion" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -f Resources/AppIcon.icns ]]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

PLIST="$APP/Contents/Info.plist"
if [[ -n "$SDK_VER" ]]; then
  /usr/libexec/PlistBuddy -c "Delete :DTPlatformName" "$PLIST" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :DTPlatformName string macosx" "$PLIST"
  /usr/libexec/PlistBuddy -c "Delete :DTPlatformVersion" "$PLIST" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :DTPlatformVersion string $SDK_VER" "$PLIST"
  /usr/libexec/PlistBuddy -c "Delete :DTSDKName" "$PLIST" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :DTSDKName string macosx$SDK_VER" "$PLIST"
fi

IDENTITY="${SIGN_ID:-${CODESIGN_IDENTITY:-$( [[ -f .sign-id ]] && head -1 .sign-id || echo - )}}"
codesign --force --sign "$IDENTITY" --options runtime --timestamp=none "$APP"
echo "Signed $([[ "$IDENTITY" == - ]] && echo ad-hoc || echo "with \"$IDENTITY\"")"
echo "Built $PWD/$APP"
echo "Run:  open \"$PWD/$APP\""

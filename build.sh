#!/bin/bash
# Builds a universal Cursomo.app with Sparkle inside, plus Cursomo.zip (for updates) and Cursomo.dmg.
#
#   ./build.sh                                  local build, signed with your Developer ID if found, else ad-hoc
#   VERSION=1.2.0 BUILD=12 ./build.sh           stamp a version into the app
#   SIGN_IDENTITY="-" ./build.sh                force ad-hoc signing
set -euo pipefail
cd "$(dirname "$0")"

ARCHS="${ARCHS:-arm64 x86_64}"
ARCH_FLAGS=()
for a in $ARCHS; do ARCH_FLAGS+=(--arch "$a"); done

swift build -c release "${ARCH_FLAGS[@]}"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)"

APP="Cursomo.app"
EXE="$APP/Contents/MacOS/Cursomo"
rm -rf "$APP" Cursomo.zip Cursomo.dmg
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/Cursomo" "$EXE"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

if [[ -n "${VERSION:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
if [[ -n "${BUILD:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"
fi

# Sparkle is a binary framework; SwiftPM keeps it in the artifacts folder.
SPARKLE_FW="$(find .build/artifacts -type d -name Sparkle.framework -path '*macos*' | head -n1)"
if [[ -z "$SPARKLE_FW" ]]; then
  echo "Sparkle.framework not found under .build/artifacts" >&2
  exit 1
fi
ditto "$SPARKLE_FW" "$APP/Contents/Frameworks/Sparkle.framework"

# Let the executable find the framework inside the bundle.
if ! otool -l "$EXE" | grep -q "@executable_path/../Frameworks"; then
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$EXE"
fi

# Prefer a Developer ID so Login Items and Gatekeeper work; fall back to ad-hoc.
IDENTITY="${SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Developer ID Application/ { print $2; exit }')
fi
[[ -z "$IDENTITY" ]] && IDENTITY="-"

SIGN=(codesign --force --sign "$IDENTITY")
if [[ "$IDENTITY" != "-" ]]; then
  # Hardened runtime and a secure timestamp, which notarization requires.
  SIGN+=(--options runtime --timestamp)
fi

# Sign Sparkle's helpers from the inside out, then the framework, then the app.
FW="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
"${SIGN[@]}" "$FW/XPCServices/Installer.xpc"
"${SIGN[@]}" --preserve-metadata=entitlements "$FW/XPCServices/Downloader.xpc"
"${SIGN[@]}" "$FW/Autoupdate"
"${SIGN[@]}" "$FW/Updater.app"
"${SIGN[@]}" "$APP/Contents/Frameworks/Sparkle.framework"
"${SIGN[@]}" "$APP"
codesign --verify --deep --strict "$APP"

./package.sh
echo "Built $APP (signed with: $IDENTITY), Cursomo.zip and Cursomo.dmg"

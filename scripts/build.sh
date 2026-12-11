#!/usr/bin/env bash
# Builds Ledgerdemain.app: compiles the Swift package in release mode,
# assembles the .app bundle, fills in Info.plist (version, commit, copyright),
# adds the app icon if Resources/AppIcon.png exists, and ad-hoc signs it with
# the bundle ID, so macOS has a stable name for it in Privacy & Security >
# Reminders. Output: build/Ledgerdemain.app. Usage: scripts/build.sh
#
# Optional environment overrides (used by release.sh):
#   LEDGERDEMAIN_VERSION   version (default: latest git tag without the "v", else 0.0.0)
#   LEDGERDEMAIN_COMMIT    build identifier (default: short commit hash, plus -dirty if modified)
set -euo pipefail

# App metadata
NAME="Ledgerdemain"
EXECUTABLE="ledgerdemain"
BUNDLE_ID="me.sheatsley.ledgerdemain"
DEVELOPER="Ryan Sheatsley"
WEBSITE="https://github.com/sheatsley/ledgerdemain"
LICENSE_NAME="MIT License"

cd "$(dirname "$0")/.."

# Version: explicit override, else the latest tag, else 0.0.0
VERSION="${LEDGERDEMAIN_VERSION:-}"
if [ -z "$VERSION" ]; then
    VERSION="$(git describe --tags --abbrev=0 2>/dev/null || true)"
    VERSION="${VERSION#v}"
    VERSION="${VERSION:-0.0.0}"
fi

# Build identifier: explicit override, else the commit hash (-dirty if modified)
COMMIT="${LEDGERDEMAIN_COMMIT:-}"
if [ -z "$COMMIT" ]; then
    COMMIT="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
    if [ "$COMMIT" != "unknown" ] && ! git diff --quiet HEAD 2>/dev/null; then
        COMMIT="$COMMIT-dirty"
    fi
fi
COPYRIGHT="© $(date +%Y) $DEVELOPER. Released under the $LICENSE_NAME."

# Compile the release binary for Apple silicon
swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

# Assemble a fresh bundle
APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$EXECUTABLE" "$APP/Contents/MacOS/$EXECUTABLE"

# Fill in the Info.plist template
sed -e "s|__NAME__|$NAME|g" \
    -e "s|__EXECUTABLE__|$EXECUTABLE|g" \
    -e "s|__BUNDLE_ID__|$BUNDLE_ID|g" \
    -e "s|__VERSION__|$VERSION|g" \
    -e "s|__COMMIT__|$COMMIT|g" \
    -e "s|__DEVELOPER__|$DEVELOPER|g" \
    -e "s|__WEBSITE__|$WEBSITE|g" \
    -e "s|__COPYRIGHT__|$COPYRIGHT|g" \
    Resources/Info.plist > "$APP/Contents/Info.plist"

# Convert Resources/AppIcon.png (1024x1024) into an .icns icon, if present
if [ -f Resources/AppIcon.png ]; then
    ICONSET="build/AppIcon.iconset"
    rm -rf "$ICONSET"
    mkdir -p "$ICONSET"
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
        sips -z $((size * 2)) $((size * 2)) Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
    plutil -replace CFBundleIconFile -string AppIcon "$APP/Contents/Info.plist"
fi

# Ad-hoc sign (Apple silicon won't run unsigned arm64 code; this is not a Developer ID signature)
codesign --force --sign - "$APP"

echo "Built $APP ($VERSION, $COMMIT)"

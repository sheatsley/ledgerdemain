#!/usr/bin/env bash
# Builds Ledgerdemain.app: compiles the Swift package in release mode,
# assembles the .app bundle, fills in Info.plist (version, commit, copyright),
# adds the app icon if Resources/AppIcon.png exists and the signed helper
# shortcut if Resources/*.shortcut does, and signs it with a self-signed
# certificate from the keychain. A stable certificate lets each new version
# keep its Reminders access and keychain items. Output: build/Ledgerdemain.app.
# Usage: scripts/build.sh
#
# Optional environment overrides (used by release.sh and the Makefile):
#   LEDGERDEMAIN_VERSION   version (default: latest git tag without the "v", else 0.0.0)
#   LEDGERDEMAIN_COMMIT    build identifier (default: short commit hash, plus -dirty if modified)
#   SIGN_IDENTITY          code signing certificate's name (default: Ledgerdemain Self-Signed,
#                          see docs/signing.md); "-" signs ad hoc, as before 0.5
set -euo pipefail

# App metadata
NAME="Ledgerdemain"
EXECUTABLE="ledgerdemain"
BUNDLE_ID="me.sheatsley.ledgerdemain"
DEVELOPER="Ryan Sheatsley"
WEBSITE="https://github.com/sheatsley/ledgerdemain"
LICENSE_NAME="MIT License"

SIGN_IDENTITY="${SIGN_IDENTITY:-Ledgerdemain Self-Signed}"

cd "$(dirname "$0")/.."

# The certificate must be in the keychain before anything is built
if [ "$SIGN_IDENTITY" != "-" ] && ! security find-identity -p codesigning | grep -qF "\"$SIGN_IDENTITY\""; then
    echo "error: no code signing certificate named \"$SIGN_IDENTITY\" in the keychain." >&2
    echo "Make it once as docs/signing.md says, or build ad hoc with: make build SIGN_IDENTITY=-" >&2
    exit 1
fi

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

# The helper shortcut that puts reminders in sections, signed with
# `shortcuts sign` (see docs/sections.md); the app opens it to be added
shopt -s nullglob
SHORTCUTS=(Resources/*.shortcut)
shopt -u nullglob
if [ "${#SHORTCUTS[@]}" -gt 0 ]; then
    cp "${SHORTCUTS[@]}" "$APP/Contents/Resources/"
else
    echo "note: no Resources/*.shortcut; this build can't offer the helper shortcut" >&2
fi

# Sign with the self-signed certificate (not a Developer ID: Gatekeeper still
# asks once), or ad hoc. Apple silicon won't run unsigned arm64 code
codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$APP"
codesign --verify --strict "$APP"

echo "Built $APP ($VERSION, $COMMIT)"

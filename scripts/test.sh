#!/usr/bin/env bash
# Runs the unit tests. Use this rather than `swift test` on a Mac: with only the
# Command Line Tools, Swift 6.4 doesn't find swift-testing's macros by itself
# ("plugin for module 'TestingMacros' not found"), so this says where they are.
# Usage: scripts/test.sh [swift test arguments]
set -euo pipefail
cd "$(dirname "$0")/.."

PLUGINS="$(xcode-select -p 2>/dev/null || true)/usr/lib/swift/host/plugins/testing"
if [ -d "$PLUGINS" ]; then
    set -- -Xswiftc -plugin-path -Xswiftc "$PLUGINS" "$@"
fi
exec swift test "$@"

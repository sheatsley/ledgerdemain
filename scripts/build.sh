#!/bin/sh
# Build ledgerdemain in release mode and ad-hoc sign it with a fixed
# identifier, so macOS has a stable name for it in Privacy & Security >
# Reminders. Extra arguments are passed to `swift build`. Prints the binary's
# path as the last line.
set -eu
cd "$(dirname "$0")/.."

swift build -c release "$@"
bin="$(swift build -c release --show-bin-path "$@")/ledgerdemain"

codesign --force --sign - --identifier me.sheatsley.ledgerdemain "$bin"
echo "$bin"

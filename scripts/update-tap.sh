#!/usr/bin/env bash
# Points the ledgerdemain cask in the sheatsley/tap Homebrew tap at a released
# version, removes the retired formula if the tap still has it, runs the tap's
# checks, shows the diff, and on confirmation commits it (signed) to the tap's
# main branch and pushes. Called by release.sh after the GitHub release is
# published, since the checks download it. If a check fails or you cancel, the
# tap is left unchanged: fix packaging/homebrew/ and run this again by hand.
# Usage: scripts/update-tap.sh X.Y.Z <sha256 of Ledgerdemain-X.Y.Z.zip>
# TAP_DIR overrides the tap checkout (default: ~/repos/homebrew-tap).
set -euo pipefail

TAP_KEY="D4FA4A5C5DA6CCB90433D9921A2405C9E6BFBE34"
TAP_DIR="${TAP_DIR:-$HOME/repos/homebrew-tap}"

die() { echo "update-tap: $*" >&2; exit 1; }

cd "$(dirname "$0")/.."
REPO_DIR="$(pwd)"
VERSION="${1:-}"
ZIP_SHA="${2:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] && [ -n "$ZIP_SHA" ] || die "usage: scripts/update-tap.sh X.Y.Z <zip sha256>"

# The tap must be a clean, up-to-date main whose HEAD Ryan signed
cd "$TAP_DIR" || die "no tap checkout at $TAP_DIR (set TAP_DIR)"
[ "$(git symbolic-ref --short HEAD)" = main ] || die "$TAP_DIR is not on main"
[ -z "$(git status --porcelain)" ] || die "$TAP_DIR has uncommitted changes"
git pull --quiet --ff-only origin main
# (the last VALIDSIG field is the primary key, which also covers its subkeys)
STATUS="$(git verify-commit --raw HEAD 2>&1)" || die "tap HEAD has no good signature"
echo "$STATUS" | awk -v key="$TAP_KEY" \
    '$1 == "[GNUPG:]" && $2 == "VALIDSIG" && $NF == key { ok = 1 } END { exit !ok }' \
    || die "tap HEAD is not signed by $TAP_KEY"

# The tap was clean, so a hard reset undoes only this script's edits
restore() { git reset --quiet --hard HEAD; git clean --quiet -f -- Casks/ledgerdemain.rb; }

# Fill in the cask, and remove the formula it replaces (dropped after 0.1.0)
mkdir -p Casks
sed -e "s/__VERSION__/$VERSION/g" -e "s/__ZIP_SHA256__/$ZIP_SHA/g" \
    "$REPO_DIR/packaging/homebrew/cask.rb" > Casks/ledgerdemain.rb
git add Casks/ledgerdemain.rb
if [ -n "$(git ls-files -- Formula/ledgerdemain.rb)" ]; then
    git rm --quiet -- Formula/ledgerdemain.rb
fi
if git diff --cached --quiet; then
    echo "The tap already has ledgerdemain $VERSION"
    exit 0
fi

# Check, show the change, and confirm before publishing
make check || { restore; die "the tap's checks failed; tap left unchanged. Fix the cause, then run: scripts/update-tap.sh $VERSION $ZIP_SHA"; }
git --no-pager diff --cached --stat
git --no-pager diff --cached -- Casks/ledgerdemain.rb
printf 'Commit and push ledgerdemain %s to the tap? [y/N] ' "$VERSION"
read -r ANSWER
if [ "$ANSWER" != y ]; then
    restore
    die "cancelled; tap left unchanged"
fi
git commit --quiet --gpg-sign="$TAP_KEY" -m "feat(ledgerdemain): update cask to $VERSION"
git verify-commit HEAD >/dev/null 2>&1 || die "the new tap commit's signature did not verify; not pushing"
git push --quiet origin main
echo "Updated the tap to ledgerdemain $VERSION"

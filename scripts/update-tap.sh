#!/usr/bin/env bash
# Points the ledgerdemain cask in the sheatsley/tap Homebrew tap at a released
# version, removes the retired formula if the tap still has it, runs the tap's
# checks, shows the diff, and on confirmation pushes it as a signed commit that
# opens a pull request into the tap's main (Gitea's refs/for/). Gitea merges that
# by itself, commit unchanged, once its security review passes, and copies main
# to GitHub, where Homebrew reads it; this waits for that. Called by release.sh
# after the GitHub release is published, since the checks download it. The tap
# checkout always ends as it was, on Gitea's main: if a check fails, you cancel,
# or the merge doesn't come, fix the cause and run this again by hand, which
# updates the pull request if it is still open.
# Usage: scripts/update-tap.sh X.Y.Z <sha256 of Ledgerdemain-X.Y.Z.zip>
# TAP_DIR overrides the tap checkout (default: ~/repos/homebrew-tap).
set -euo pipefail

TAP_KEY="D4FA4A5C5DA6CCB90433D9921A2405C9E6BFBE34"
TAP_GITHUB="https://github.com/sheatsley/homebrew-tap.git"
TAP_DIR="${TAP_DIR:-$HOME/repos/homebrew-tap}"

die() { echo "update-tap: $*" >&2; exit 1; }

cd "$(dirname "$0")/.."
REPO_DIR="$(pwd)"
VERSION="${1:-}"
ZIP_SHA="${2:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] && [ -n "$ZIP_SHA" ] || die "usage: scripts/update-tap.sh X.Y.Z <zip sha256>"
AGAIN="scripts/update-tap.sh $VERSION $ZIP_SHA"

# The tap must be a clean, up-to-date main whose HEAD Ryan signed
cd "$TAP_DIR" || die "no tap checkout at $TAP_DIR (set TAP_DIR)"
[ "$(git symbolic-ref --short HEAD)" = main ] || die "$TAP_DIR is not on main"
[ -z "$(git status --porcelain)" ] || die "$TAP_DIR has uncommitted changes"
git pull --quiet --ff-only origin main
BASE="$(git rev-parse HEAD)"
[ "$BASE" = "$(git rev-parse origin/main)" ] || die "$TAP_DIR has commits that aren't on origin/main"
# (the last VALIDSIG field is the primary key, which also covers its subkeys)
STATUS="$(git verify-commit --raw HEAD 2>&1)" || die "tap HEAD has no good signature"
echo "$STATUS" | awk -v key="$TAP_KEY" \
    '$1 == "[GNUPG:]" && $2 == "VALIDSIG" && $NF == key { ok = 1 } END { exit !ok }' \
    || die "tap HEAD is not signed by $TAP_KEY"

# However this ends, put the checkout back. It was clean and in sync, so this
# undoes only this script's edits and commit
restore() { git reset --quiet --hard "$BASE"; git clean --quiet -f -- Casks/ledgerdemain.rb; }
trap restore EXIT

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
make check || die "the tap's checks failed; tap left unchanged. Fix the cause, then run: $AGAIN"
git --no-pager diff --cached --stat
git --no-pager diff --cached -- Casks/ledgerdemain.rb
printf 'Open a pull request for ledgerdemain %s in the tap? [y/N] ' "$VERSION"
read -r ANSWER
[ "$ANSWER" = y ] || die "cancelled; tap left unchanged. To try again: $AGAIN"
git commit --quiet --gpg-sign="$TAP_KEY" -m "feat(ledgerdemain): update cask to $VERSION"
COMMIT="$(git rev-parse HEAD)"
git verify-commit "$COMMIT" >/dev/null 2>&1 || die "the new tap commit's signature did not verify; not pushing"

# Open the pull request, or replace the commit of the one still open for this
# version (force-push affects only that pull request)
git push -o force-push origin "HEAD:refs/for/main/ledgerdemain-$VERSION" \
    || die "the push failed; tap left unchanged. Fix the cause, then run: $AGAIN"
restore

# Gitea merges the commit unchanged, so it is done once GitHub's main holds it
echo "Waiting for the pull request to merge and reach GitHub (up to 20 minutes; Ctrl-C only stops the wait)..."
TRIES=0
until git fetch --quiet "$TAP_GITHUB" main 2>/dev/null \
    && git merge-base --is-ancestor "$COMMIT" FETCH_HEAD; do
    TRIES=$((TRIES + 1))
    [ "$TRIES" -lt 120 ] || die "the release is out, but the tap on GitHub doesn't have ledgerdemain $VERSION yet. Its pull request (link above) merges by itself once its security review passes, if Gitea's merger covers the tap. If the tap's main has moved on since, run: $AGAIN"
    sleep 10
done
echo "Updated the tap to ledgerdemain $VERSION"

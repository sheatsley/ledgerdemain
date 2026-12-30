#!/usr/bin/env bash
# Cuts a Ledgerdemain release from the Mac: checks the repo is clean and in
# sync with origin (Gitea), builds the app, zips it, makes a signed tag, waits
# until Gitea has passed it on to GitHub, publishes a GitHub release with the
# zip attached and the matching CHANGELOG.md section as notes, then updates the
# Homebrew tap.
# Usage: scripts/release.sh X.Y.Z   (or: make release VERSION=X.Y.Z), with the
# GitHub token in the environment for gh (Ryan: prefix it with `gtok github`)
set -euo pipefail

REPO="sheatsley/ledgerdemain"
NAME="Ledgerdemain"

die() { echo "error: $*" >&2; exit 1; }

cd "$(dirname "$0")/.."

# Validate the version argument
VERSION="${1:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "usage: scripts/release.sh X.Y.Z"
TAG="v$VERSION"

# The GitHub CLI must be installed and signed in
command -v gh >/dev/null || die "the GitHub CLI is required (brew install gh)"
gh auth status >/dev/null 2>&1 || die "sign in to GitHub first (gh auth login)"

# On main, clean, in sync with origin, and the tag is new
[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || die "releases are cut from main"
[ -z "$(git status --porcelain)" ] || die "the working tree has uncommitted changes"
git fetch --quiet --tags origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "main isn't in sync with origin/main (push or pull first)"
! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || die "tag $TAG already exists"

# This version's release notes from CHANGELOG.md
NOTES="$(awk -v v="$VERSION" '
    $0 ~ "^## \\[" v "\\]" { found = 1; next }
    found && /^## \[/      { exit }
    /^\[[^]]+\]: /         { next }
    found                  { print }
' CHANGELOG.md)"
[ -n "$(printf '%s' "$NOTES" | tr -d '[:space:]')" ] || die "add a '## [$VERSION]' section to CHANGELOG.md first"

# Releases are signed with the certificate, so updates keep their permissions.
# Every other build is ad hoc (docs/signing.md)
SIGN_IDENTITY="${SIGN_IDENTITY:-Ledgerdemain Self-Signed}"
[ "$SIGN_IDENTITY" != "-" ] || die "releases aren't signed ad hoc; unset SIGN_IDENTITY"

# Tests, then build and zip the app (ditto keeps the bundle's metadata intact)
scripts/test.sh
LEDGERDEMAIN_VERSION="$VERSION" SIGN_IDENTITY="$SIGN_IDENTITY" scripts/build.sh
ZIP="build/$NAME-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "build/$NAME.app" "$ZIP"
ZIP_SHA="$(shasum -a 256 "$ZIP" | awk '{print $1}')"

# Signed tag, checked, then pushed (only after the build succeeded)
git tag --sign "$TAG" -m "$NAME $VERSION"
git tag --verify "$TAG" >/dev/null 2>&1 || { git tag --delete "$TAG" >/dev/null; die "the signature on tag $TAG did not verify; tag removed, nothing pushed"; }
git push --quiet origin "$TAG"

# Gitea passes the tag on to GitHub, usually within seconds and at the latest
# on its next retry (15 minutes). The release needs it there, unchanged
TAG_SHA="$(git rev-parse "refs/tags/$TAG")"
echo "Waiting for $TAG to reach GitHub..."
TRIES=0
until [ "$(git ls-remote "https://github.com/$REPO.git" "refs/tags/$TAG" | cut -f 1)" = "$TAG_SHA" ]; do
    TRIES=$((TRIES + 1))
    if [ "$TRIES" -gt 120 ]; then
        printf '%s\n' "$NOTES" > build/release-notes.md
        echo "error: $TAG is on origin but not on GitHub after 20 minutes. Check the mirror, then finish with:" >&2
        echo "  gh release create $TAG $ZIP --repo $REPO --title '$NAME $VERSION' --notes-file build/release-notes.md --verify-tag" >&2
        echo "  scripts/update-tap.sh $VERSION $ZIP_SHA" >&2
        exit 1
    fi
    sleep 10
done

# Publish the GitHub release with the zip attached
gh release create "$TAG" "$ZIP" \
    --repo "$REPO" \
    --title "$NAME $VERSION" \
    --notes "$NOTES" \
    --verify-tag

# Point the Homebrew cask at the new release
scripts/update-tap.sh "$VERSION" "$ZIP_SHA"

echo "Released $NAME $VERSION: https://github.com/$REPO/releases/tag/$TAG"

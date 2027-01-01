#!/bin/bash
# Cuts a release: tests, builds, zips, tags, and publishes to GitHub.
#
#   ./scripts/release.sh 0.2.0
#
# Run it from a clean checkout of main that matches GitHub's. It stops before
# changing anything if you are on another branch, if any file is uncommitted
# or untracked, if main here has commits GitHub doesn't (or the other way
# round), or if the tests fail. The repository is public, and the only thing a
# release adds to it is the version number.
#
# If it fails partway, before anything reached GitHub, it puts the checkout
# back as it found it, so it can simply be run again.
#
# A .zip rather than the .dmg, because `install.sh` fetches it with `gh` and
# `ditto` unpacks it without ever touching quarantine. The .dmg exists for
# anyone who would rather drag an icon, and is worth attaching too once the app
# is notarized.

set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

VERSION="${1:-}"
[[ -n "$VERSION" ]] || { echo "usage: ./scripts/release.sh <version>" >&2; exit 2; }

REPO="${FREE_FLOW_REPO:-matsumediastorage-beep/free-flow}"
BUNDLE="$ROOT/build/Flow.app"
ZIP="$ROOT/build/FreeFlow-$VERSION.zip"

stop() { echo "!! $1" >&2; exit 1; }

# The commit this release starts from, once the checks below have passed.
START=""
PUSHED=false

# Whatever this run changed here that never reached GitHub: the stamped
# version number, and the release commit if it got that far. Left in place,
# either one makes the next attempt refuse to start. The checkout was clean
# and identical to GitHub's main at START, so going back to it discards
# nothing but this run's own work.
undo_unpublished() {
  if [[ -n "$START" ]] && ! $PUSHED; then
    git reset -q --hard "$START" || true
  fi
}
trap undo_unpublished EXIT

echo "==> Checking the checkout"
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
[[ "$BRANCH" == "main" ]] \
  || stop "Releases are cut from main, and this is '$BRANCH'. Nothing was changed."

# The old script ran `git add -A` here, which published whatever happened to
# be sitting in the folder: notes, exports, a key in a scratch file.
if [[ -n "$(git status --porcelain)" ]]; then
  git status --short >&2
  stop "These files are uncommitted or untracked. Commit them through a pull
   request, or move them out of the folder, then run this again. Nothing was changed."
fi

# `git push origin HEAD` publishes every commit GitHub doesn't have yet, not
# only the release commit. So there must be none, and nothing missing either.
git fetch --quiet origin main \
  || stop "Couldn't reach GitHub to compare with its main. Nothing was changed."
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] \
  || stop "main here is not the same as main on GitHub: there are commits here
   that were never pushed, or commits there that were never pulled. Releases
   are cut from exactly what is on GitHub. Nothing was changed."

echo "==> Testing"
swift run FlowTests --skip-permissions \
  || stop "The tests failed, so nothing was released or changed."

START="$(git rev-parse HEAD)"

echo "==> Stamping version $VERSION"
# sed, not PlistBuddy. PlistBuddy rewrites the entire file — it strips the
# comments and alphabetises the keys — so a version bump would silently delete
# the notes explaining why LSUIElement is absent. This touches one line.
/usr/bin/sed -i '' -E \
  "/<key>CFBundleShortVersionString<\/key>/{n;s|<string>[^<]*</string>|<string>$VERSION</string>|;}" \
  "$ROOT/Resources/Info.plist"

ACTUAL="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist")"
[[ "$ACTUAL" == "$VERSION" ]] || { echo "!! Version stamp failed (got '$ACTUAL')" >&2; exit 1; }

echo "==> Building"
"$ROOT/scripts/build-app.sh" release

echo "==> Zipping"
rm -f "$ZIP"
# ditto -k preserves the bundle's signature and symlinks; `zip` does not.
ditto -c -k --keepParent "$BUNDLE" "$ZIP"

echo "==> Tagging"
# Only the version number. The checkout was clean when this started, so that
# is the only tracked change there can be.
git add Resources/Info.plist
git commit -m "Release $VERSION" || echo "    (nothing to commit)"
git tag -f "v$VERSION"
git push origin HEAD
PUSHED=true
# --force so re-cutting the same version (a bad build, a last-minute fix)
# moves the tag instead of failing. `--tags` alone never overwrites.
git push origin --force "refs/tags/v$VERSION"

echo "==> Publishing"
gh release create "v$VERSION" "$ZIP" \
  -R "$REPO" \
  --title "Free Flow $VERSION" \
  --notes "Install: \`gh repo clone $REPO -- --depth 1 && cd free-flow && ./install.sh\`" \
  || gh release upload "v$VERSION" "$ZIP" -R "$REPO" --clobber

echo "==> Done: $ZIP"

#!/bin/bash
# Free Flow installer.
#
#   curl -fsSL https://raw.githubusercontent.com/matsumediastorage-beep/free-flow/main/install.sh | bash
#
# Downloads the latest release and installs it to /Applications.
#
# Why a Terminal installer rather than "download the DMG and double-click":
# macOS attaches a `com.apple.quarantine` flag to anything a browser downloads,
# and Gatekeeper refuses to open a quarantined app that Apple has not notarized.
# Free Flow is signed with a self-signed certificate, not an Apple Developer ID,
# so a browser download would be blocked. A file fetched by `gh` or `curl` never
# gets the quarantine flag in the first place, so the app opens normally.
#
# This removes no security check — it never acquires one. The tradeoff is real
# and worth saying plainly: you are trusting whoever published this repo rather
# than Apple's notarization. Fine for an internal team tool; for anything wider,
# notarize it properly (see scripts/notarize.sh).

set -euo pipefail

REPO="${FREE_FLOW_REPO:-matsumediastorage-beep/free-flow}"
# Where the app goes. FREE_FLOW_APP exists so the installer can be run against
# a scratch folder (scripts/test-scripts.sh does); everyone else gets
# /Applications. FREE_FLOW_NO_LAUNCH=1 installs without opening the app.
APP="${FREE_FLOW_APP:-/Applications/Flow.app}"
BUNDLE_ID="com.matsumedia.flow"
APP_DIR="$(dirname "$APP")"
TMP="$(mktemp -d)"

# The new copy is put together next to the old one and the two are swapped at
# the very end, so at every moment there is a complete app to go back to.
STAGED="$APP_DIR/.Flow.installing.$$"
PREVIOUS="$APP_DIR/.Flow.previous.$$"
SUDO=""

# Runs however the script ends, including Ctrl-C and a failed step.
finish() {
  # A second, impatient Ctrl-C must not stop this halfway: it is the part
  # that puts the old copy back.
  trap '' INT TERM HUP
  # Stopped between moving the old copy aside and moving the new one in.
  if [[ -e "$PREVIOUS" && ! -e "$APP" ]]; then
    if $SUDO mv "$PREVIOUS" "$APP" 2>/dev/null; then
      say "Your existing copy was put back. Open it again to keep using it."
    else
      printf '!! Your existing copy is at %s\n   Rename it to %s to get it back.\n' \
        "$PREVIOUS" "$(basename "$APP")" >&2
    fi
  fi
  [[ ! -e "$STAGED" ]] || $SUDO rm -rf "$STAGED" 2>/dev/null || true
  rm -rf "$TMP"
}
trap finish EXIT
trap 'exit 130' INT TERM HUP

say()  { printf '\033[1m==>\033[0m %s\n' "$1"; }
fail() { printf '\033[1;31m!!\033[0m %s\n' "$1" >&2; exit 1; }

# Process ids of the copy at $APP, and of no other. The command line has to
# begin with this exact path. Matching it as a pattern (pgrep -f, as this used
# to) also catches a copy in ~/Applications, whose path ends the same way.
running_copy() {
  local exe="$APP/Contents/MacOS/Flow" pid command
  ps -axww -o pid=,command= | while read -r pid command; do
    if [[ "$command" == "$exe" || "$command" == "$exe "* ]]; then echo "$pid"; fi
  done
}

# Quits the copy being replaced, and only that one. The old line was
# `tell application "Flow" to quit`, which goes by name: it could reach a
# different app called Flow, or a second copy of this one running from
# somewhere else. This goes by the app's location on disk.
quit_running_app() {
  [[ -n "$(running_copy)" ]] || return 0
  # Ask first, so it saves its history on the way out.
  osascript -e 'on run argv' -e 'tell application (item 1 of argv) to quit' -e 'end run' \
    "$APP" >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    [[ -n "$(running_copy)" ]] || return 0
    sleep 0.5
  done
  # It didn't answer, so stop it.
  # shellcheck disable=SC2046  # one argument per process id is the point
  kill $(running_copy) 2>/dev/null || true
  sleep 1
}

# --- Machine checks ---------------------------------------------------------

[[ "$(uname -s)" == "Darwin" ]] || fail "Free Flow is macOS only."

if [[ "$(uname -m)" != "arm64" ]]; then
  fail "Free Flow needs an Apple Silicon Mac (M-series). The speech model runs
   on the Neural Engine, and there is no Intel build."
fi

MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
if (( MAJOR < 14 )); then
  fail "Free Flow needs macOS 14 or later. This Mac is on $(sw_vers -productVersion)."
fi

# --- Download ---------------------------------------------------------------

say "Finding the latest release"
API="https://api.github.com/repos/$REPO/releases/latest"
URL="$(curl -fsSL "$API" 2>/dev/null \
  | grep '"browser_download_url"' \
  | grep -o 'https://[^"]*\.zip' \
  | head -1 || true)"

if [[ -z "$URL" ]]; then
  fail "Couldn't find a release to download.

   Check your internet connection, or see:
   https://github.com/$REPO/releases"
fi

say "Downloading $(basename "$URL")"
curl -fL --progress-bar "$URL" -o "$TMP/Flow.zip" || fail "Download failed."

say "Unpacking"
# ditto, not unzip: it preserves the code signature and the bundle's symlinks.
ditto -x -k "$TMP/Flow.zip" "$TMP/unpacked" || fail "Could not unpack the archive."

SOURCE="$(find "$TMP/unpacked" -maxdepth 2 -name "Flow.app" -type d | head -1)"
[[ -n "$SOURCE" ]] || fail "No Flow.app inside the archive."

# --- Check the download -----------------------------------------------------

# Before anything on this Mac is touched. A download that was cut off, or
# changed on the way, no longer matches the seal it was signed with.
say "Checking the download"
if ! SEAL="$(codesign --verify --deep "$SOURCE" 2>&1)"; then
  # The app is signed with a certificate that exists only on the publisher's
  # Mac. If this Mac says it can't vouch for that certificate, that is about
  # the signer, not the files, and no reason to refuse: installing is already
  # a decision to trust whoever published the release. Anything else means
  # the files are not the ones that were signed.
  case "$SEAL" in
    *CSSMERR_TP_NOT_TRUSTED*) ;;
    *) fail "The download is damaged or incomplete, so nothing was changed.
   Run the installer again." ;;
  esac
fi

FOUND_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' \
  "$SOURCE/Contents/Info.plist" 2>/dev/null || true)"
[[ "$FOUND_ID" == "$BUNDLE_ID" ]] \
  || fail "The download isn't Free Flow (it calls itself '${FOUND_ID:-nothing}'),
   so nothing was changed."

# --- Install ----------------------------------------------------------------

# /Applications must be the destination, not ~/Downloads: macOS keys the
# Accessibility and Input Monitoring grants to the app's path, so a copy that
# moves later silently loses its permissions.
say "Installing to $APP"
[[ -d "$APP_DIR" ]] || fail "There is no folder at $APP_DIR."

if [[ ! -w "$APP_DIR" ]]; then
  say "Needs an administrator password to write to $APP_DIR"
  sudo -v || fail "Install failed. Nothing was changed."
  SUDO="sudo"
fi

# The whole new copy goes in beside the old one first. If this fails (a full
# disk, a refused password), the app that was already here has not been
# touched, and is still running if it was.
if ! $SUDO cp -R "$SOURCE" "$STAGED" 2>/dev/null; then
  fail "Couldn't copy the new version into $APP_DIR.
   Your existing copy was not changed."
fi
[[ -z "$SUDO" ]] || sudo chown -R "$(id -u):$(id -g)" "$STAGED"

if [[ -e "$APP" ]]; then
  say "Replacing the existing install"
  # Only now, with the new copy complete, does the old one stop.
  quit_running_app
  $SUDO mv "$APP" "$PREVIOUS" \
    || fail "Couldn't move the existing copy out of the way. It was not changed."
fi

# Both moves are renames inside one folder: quick, and either done or not.
# If this one fails or is interrupted, `finish` puts the old copy back.
$SUDO mv "$STAGED" "$APP" || fail "Couldn't move the new version into place."

if [[ -e "$PREVIOUS" ]]; then
  $SUDO rm -rf "$PREVIOUS" 2>/dev/null \
    || say "Left the old copy at $PREVIOUS (it couldn't be removed). It is safe to delete."
fi

if [[ -z "${FREE_FLOW_NO_LAUNCH:-}" ]]; then
  say "Launching Free Flow"
  open "$APP"
fi

cat <<'EOF'

  Installed.

  Free Flow will now ask for three permissions. macOS requires a human to grant
  each one — no app can do it for itself. The setup window links straight to
  the right page for each:

      Accessibility     pastes text into whatever app you are using
      Input Monitoring  notices when you hold the dictation key
      Microphone        hears you

  If another dictation app is installed, check you tick the right one.

  Then it downloads about 600MB of speech model, once. The menu bar shows
  progress. After that it works entirely offline.

  To use it: hold Left Shift for a moment, talk, release. The text appears
  at your cursor. Prefer another key? Dashboard > Settings > Dictation key.

EOF

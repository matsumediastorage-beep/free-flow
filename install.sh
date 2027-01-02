#!/bin/bash
# Dictate installer.
#
#   curl -fsSL https://raw.githubusercontent.com/matsumediastorage-beep/free-flow/main/install.sh | bash
#
# Downloads the latest release and installs it to /Applications. The app was
# called Flow before 0.4.0, so a release holds either Dictate.app or Flow.app.
# This takes both, and a Dictate download replaces an old Flow.app.
#
# Why a Terminal installer rather than "download the DMG and double-click":
# macOS attaches a `com.apple.quarantine` flag to anything a browser downloads,
# and Gatekeeper refuses to open a quarantined app that Apple has not notarized.
# The app is signed with a self-signed certificate, not an Apple Developer ID,
# so a browser download would be blocked. A file fetched by `gh` or `curl` never
# gets the quarantine flag in the first place, so the app opens normally.
#
# This removes no security check — it never acquires one. The tradeoff is real
# and worth saying plainly: you are trusting whoever published this repo rather
# than Apple's notarization. Fine for an internal team tool; for anything wider,
# notarize it properly (see scripts/notarize.sh).

set -euo pipefail

REPO="${FREE_FLOW_REPO:-matsumediastorage-beep/free-flow}"
BUNDLE_ID="com.matsumedia.flow"
TMP="$(mktemp -d)"
SUDO=""

# Known only once the download has been unpacked and checked. Until then they
# are empty, and `finish` has nothing to put back.
APP=""      # where the new app goes
APP_DIR=""  # the folder that is in
STAGED=""   # the new copy, until it is moved into place
OLD=()      # the installed copies it replaces, the one at $APP first

# What `finish` needs to know to say where a run that stopped partway left things.
READY=""    # set once the new copy is complete at $STAGED
ASKED=""    # set once a running copy has been asked to quit
TOLD=""     # the old copies already reported as left behind

# Where an old copy waits while the new one is moved into place: hidden, in the
# same folder, and under its own name.
aside() { echo "$APP_DIR/.$(basename "$1" .app).previous.$$"; }

# remove_old <path>: removes an old copy that was moved aside, or says, once,
# that it is still there.
remove_old() {
  if $SUDO rm -rf "$1" 2>/dev/null || [[ "$TOLD" == *"$1"* ]]; then return 0; fi
  TOLD="$TOLD $1"
  say "Left the old copy at $1 (it couldn't be removed). It is safe to delete."
}

# Runs however the script ends, including Ctrl-C and a failed step.
finish() {
  local status=$?
  # A second, impatient Ctrl-C must not stop this halfway: it is the part
  # that puts the old copy back.
  trap '' INT TERM HUP
  # Nor may a line that can't be printed, when the Terminal window is gone.
  set +e
  local old previous swapped="" moved="" restored=""
  # The swap is done once the new copy has left its staging path for $APP (the
  # old copy there is always the first one moved aside). This is read from the
  # disk, not from a variable set after the move, because an interruption can
  # land between the two. (Before the new copy was complete there was nothing to
  # swap: a copy that failed at once isn't at its staging path either.)
  [[ -z "$READY" || -e "$STAGED" || ! -e "$APP" ]] || swapped=1
  # (An empty list counts as unset in the bash that macOS ships, hence the +.)
  for old in ${OLD[@]+"${OLD[@]}"}; do
    previous="$(aside "$old")"
    [[ -e "$previous" ]] || continue
    moved=1
    if [[ -n "$swapped" ]]; then
      # The new app is in place. Only the tidying up was cut short.
      remove_old "$previous"
    elif [[ ! -e "$old" ]] && $SUDO mv "$previous" "$old" 2>/dev/null; then
      restored=1
    else
      printf '!! Your existing copy is at %s\n   Rename it to %s to get it back.\n' \
        "$previous" "$(basename "$old")" >&2
    fi
  done
  [[ -z "$restored" ]] || say "Your existing copy was put back. Open it again to keep using it."
  if [[ "$status" != 0 && -n "$swapped" ]]; then
    say "The new version is installed. Open it to start using it."
  elif [[ "$status" != 0 && -z "$moved" && -n "$ASKED" ]]; then
    say "Your existing copy was not changed. Open it again to keep using it."
  fi
  [[ -z "$STAGED" || ! -e "$STAGED" ]] || $SUDO rm -rf "$STAGED" 2>/dev/null || true
  rm -rf "$TMP"
}
trap finish EXIT
trap 'exit 130' INT TERM HUP

say()  { printf '\033[1m==>\033[0m %s\n' "$1"; }
fail() { printf '\033[1;31m!!\033[0m %s\n' "$1" >&2; exit 1; }

# The bundle ID of the app at this path, or nothing if it has none to read.
bundle_id() {
  [[ -f "$1/Contents/Info.plist" ]] || return 0
  /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true
}

# running_copy <bundle>: process ids of that copy, and of no other. The command
# line has to begin with this exact path. Matching it as a pattern (pgrep -f, as
# this used to) also catches a copy in ~/Applications, whose path ends the same
# way.
running_copy() {
  local exe="$1/Contents/MacOS/Flow" pid command
  ps -axww -o pid=,command= | while read -r pid command; do
    if [[ "$command" == "$exe" || "$command" == "$exe "* ]]; then echo "$pid"; fi
  done
}

# quit_running_app <bundle>: quits that copy, and only that one. The old line was
# `tell application "Flow" to quit`, which goes by name: it could reach a
# different app called Flow, or a second copy of this one running from
# somewhere else. This goes by the app's location on disk.
quit_running_app() {
  [[ -n "$(running_copy "$1")" ]] || return 0
  # Ask first, so it saves its history on the way out.
  ASKED=1
  osascript -e 'on run argv' -e 'tell application (item 1 of argv) to quit' -e 'end run' \
    "$1" >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    [[ -n "$(running_copy "$1")" ]] || return 0
    sleep 0.5
  done
  # It didn't answer, so stop it.
  # shellcheck disable=SC2046  # one argument per process id is the point
  kill $(running_copy "$1") 2>/dev/null || true
  sleep 1
}

# --- Machine checks ---------------------------------------------------------

[[ "$(uname -s)" == "Darwin" ]] || fail "This app is macOS only."

if [[ "$(uname -m)" != "arm64" ]]; then
  fail "This app needs an Apple Silicon Mac (M-series). The speech model runs
   on the Neural Engine, and there is no Intel build."
fi

MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
if (( MAJOR < 14 )); then
  fail "This app needs macOS 14 or later. This Mac is on $(sw_vers -productVersion)."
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

# Dictate.app if there is one, otherwise the app under its older name.
for BUNDLE in Dictate.app Flow.app; do
  SOURCE="$(find "$TMP/unpacked" -maxdepth 2 -name "$BUNDLE" -type d | head -1)"
  [[ -z "$SOURCE" ]] || break
done
[[ -n "$SOURCE" ]] || fail "No app inside the archive."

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

FOUND_ID="$(bundle_id "$SOURCE")"
[[ "$FOUND_ID" == "$BUNDLE_ID" ]] \
  || fail "The download isn't this app (it calls itself '${FOUND_ID:-nothing}'), so nothing was changed."

# What the download calls itself. Everything said from here on uses it.
NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleName' \
  "$SOURCE/Contents/Info.plist" 2>/dev/null || true)"
NAME="${NAME:-${BUNDLE%.app}}"

# --- Decide what to replace -------------------------------------------------

# FREE_FLOW_APP (the whole path) and FREE_FLOW_APPS_DIR (only the folder) exist
# so the installer can be run against a scratch folder (scripts/test-scripts.sh
# does); everyone else gets /Applications. FREE_FLOW_NO_LAUNCH=1 installs
# without opening the app.
APP="${FREE_FLOW_APP:-${FREE_FLOW_APPS_DIR:-/Applications}/$BUNDLE}"
APP_DIR="$(dirname "$APP")"

if [[ "$BUNDLE" == "Flow.app" && "$(bundle_id "$APP_DIR/Dictate.app")" == "$BUNDLE_ID" ]]; then
  fail "Dictate is already installed here, and this download is the older version. Nothing was changed."
fi
# Dictate is a common name. Another product's app is never replaced.
if [[ "$BUNDLE" == "Dictate.app" && -e "$APP" && "$(bundle_id "$APP")" != "$BUNDLE_ID" ]]; then
  fail "A different app is already at $APP. Nothing was changed. Move or rename that app, then run this again."
fi

[[ ! -e "$APP" ]] || OLD+=("$APP")
if [[ "$BUNDLE" == "Dictate.app" ]]; then
  for BESIDE in "$APP_DIR/Flow.app" "$APP_DIR/Dictate.app"; do
    # -ef: the destination itself, already on the list.
    if [[ ! -e "$BESIDE" || "$BESIDE" -ef "$APP" ]]; then
      continue
    elif [[ "$(bundle_id "$BESIDE")" == "$BUNDLE_ID" ]]; then
      OLD+=("$BESIDE")
    else
      say "Left $BESIDE alone: it is a different app with the same name."
    fi
  done
fi

# --- Install ----------------------------------------------------------------

# /Applications must be the destination, not ~/Downloads: it is where the next
# install looks for the copy to replace. Permissions do not depend on it. macOS
# keys those grants to the bundle ID and the signature, and they survived the
# move to Dictate.app in 0.4.0.
say "Installing $NAME to $APP"
[[ -d "$APP_DIR" ]] || fail "There is no folder at $APP_DIR."

if [[ ! -w "$APP_DIR" ]]; then
  say "Needs an administrator password to write to $APP_DIR"
  sudo -v || fail "Install failed. Nothing was changed."
  SUDO="sudo"
fi

# The new copy is put together next to the old one and the two are swapped at
# the very end, so at every moment there is a complete app to go back to. If
# this fails (a full disk, a refused password), the app that was already here
# has not been touched, and is still running if it was.
STAGED="$APP_DIR/.${BUNDLE%.app}.installing.$$"
if ! $SUDO cp -R "$SOURCE" "$STAGED" 2>/dev/null; then
  fail "Couldn't copy the new version into $APP_DIR.
   Your existing copy was not changed."
fi
[[ -z "$SUDO" ]] || sudo chown -R "$(id -u):$(id -g)" "$STAGED"
READY=1

if (( ${#OLD[@]} > 0 )); then
  say "Replacing the existing install"
  # Only now, with the new copy complete, does the old one stop.
  for old in "${OLD[@]}"; do quit_running_app "$old"; done
  # Something already at the waiting place would swallow the old copy, so that
  # counts as a failure too.
  for old in "${OLD[@]}"; do
    previous="$(aside "$old")"
    { [[ ! -e "$previous" ]] && $SUDO mv "$old" "$previous"; } \
      || fail "Couldn't move the existing copy out of the way. It was not changed."
  done
fi

# These moves are renames inside one folder: quick, and either done or not.
# If one fails or is interrupted, `finish` puts every old copy back.
$SUDO mv "$STAGED" "$APP" || fail "Couldn't move the new version into place."

for old in ${OLD[@]+"${OLD[@]}"}; do
  remove_old "$(aside "$old")"
done

if [[ -z "${FREE_FLOW_NO_LAUNCH:-}" ]]; then
  say "Launching $NAME"
  open "$APP"
fi

if [[ "$BUNDLE" == "Dictate.app" ]]; then
  SETTINGS="Menu bar icon > Open Dictate > Settings"
else
  SETTINGS="Dashboard > Settings"
fi

cat <<EOF

  Installed.

  $NAME will now ask for three permissions. macOS requires a human to grant
  each one — no app can do it for itself. The setup window links straight to
  the right page for each:

      Accessibility     pastes text into whatever app you are using
      Input Monitoring  notices when you hold the dictation key
      Microphone        hears you

  If another dictation app is installed, check you tick the right one.

  Then it downloads about 600MB of speech model, once. The menu bar shows
  progress. After that it works entirely offline.

  To use it: hold Left Shift for a moment, talk, release. The text appears
  at your cursor. Prefer another key? $SETTINGS > Dictation key.

EOF

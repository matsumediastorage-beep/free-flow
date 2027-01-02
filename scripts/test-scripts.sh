#!/bin/bash
# Tests for install.sh, release.sh, and the scripts that build the app and its
# disk image.
#
#   ./scripts/test-scripts.sh
#
# These do things that can't be undone on a real machine: replace the installed
# app, or push to a public repository. So they are run here against throwaway
# folders only:
#
#   install.sh  installs into a temp folder (FREE_FLOW_APP, or
#               FREE_FLOW_APPS_DIR for its default name), never opens the
#               app (FREE_FLOW_NO_LAUNCH), and gets its "download" from a
#               stand-in `curl` that serves a tiny fake app. No network, and
#               no message is sent to any real app: `osascript` is a stand-in.
#               `open`, `pkill` and `killall` are too, for every script here.
#   release.sh  runs inside a scratch git repository whose "origin" is another
#               temp folder, with stand-ins for `swift`, `gh` and `security`.
#               Nothing is built for real, nothing is signed with a real
#               certificate, and nothing leaves this Mac.
#   build-app.sh, package-dmg.sh
#               run inside a scratch copy too. --install goes to a temp folder
#               (FREE_FLOW_APPS_DIR), and `hdiutil` is a stand-in.
#   update.sh, notarize.sh, reset-tcc.sh
#               are never run, only read.

set -uo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

# Without this override install.sh would act on /Applications. Never run the
# tests against a copy that lacks it.
grep -q 'APP="${FREE_FLOW_APP:-' "$ROOT/install.sh" || {
  echo "!! install.sh has no FREE_FLOW_APP override; refusing to run it." >&2
  exit 2
}

# folder_override_ok <script>: true when the only way its code (comment lines
# aside) reaches /Applications is the folder override, so a test can point the
# script at a throwaway folder instead. Letter case is ignored, because
# /applications is the same folder on a normal Mac disk. The script may not
# set or unset the override either: that would undo what the test asked for.
folder_override_ok() {
  local override='${FREE_FLOW_APPS_DIR:-/Applications}' code rest
  code="$(grep -v '^[[:space:]]*#' "$1")"
  [[ "$code" == *"$override"* ]] || return 1
  [[ "$code" != *FREE_FLOW_APPS_DIR=* ]] || return 1
  ! grep -qE 'unset[[:space:]]([^;&|]*[[:space:]])?FREE_FLOW_APPS_DIR' <<< "$code" || return 1
  rest="$(tr '[:upper:]' '[:lower:]' <<< "${code//"$override"/}")"
  [[ "$rest" != */applications* && "$rest" != *applications/* ]]
}
for script in install.sh scripts/build-app.sh; do
  folder_override_ok "$ROOT/$script" || {
    echo "!! $script can reach /Applications without FREE_FLOW_APPS_DIR; refusing to run it." >&2
    exit 2
  }
done

WORK="$(mktemp -d)"
# Everything below deletes files and stops programs by this path, and puts the
# stand-in tools inside it. With no folder those would act on "/" and on the
# real tools, so there is nothing safe to do but stop.
if [[ -z "$WORK" || ! -d "$WORK" || "$WORK" != /*/* ]]; then
  echo "!! Couldn't make a temp folder to work in; not running." >&2
  exit 2
fi
# Anything still running out of the temp folder is one of the fake apps below.
# By full path, so this is always the real pkill and never the stand-in below.
trap '/usr/bin/pkill -f "^$WORK/" 2>/dev/null; chmod -R u+w "$WORK" 2>/dev/null; rm -rf "$WORK"' EXIT

# The scratch repositories must not pick up this Mac's git setup (a signing
# key, hooks), or be pointed at a real repository by the environment.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

PASSED=0
FAILED=()
LOG="$WORK/last-run.log"

ok()   { PASSED=$((PASSED + 1)); echo "  ✓ $1"; }
bad()  { FAILED+=("$1"); echo "  ✗ $1"; [[ -z "${2:-}" ]] || echo "      $2"; }
check() {  # check "what should be true" <command...>
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name" "last lines: $(tail -3 "$LOG" 2>/dev/null | tr '\n' ' ')"; fi
}
is_eq() { [[ "$1" == "$2" ]]; }
not()   { ! "$@"; }
# at_least <value> <floor>: compares version numbers, so 0.10.0 is above 0.4.0.
at_least() { [[ "$(printf '%s\n' "$1" "$2" | sort -V | head -1)" == "$2" ]]; }
# plist <key> [file]: one value from Resources/Info.plist, or the file given.
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "${2:-$ROOT/Resources/Info.plist}" 2>/dev/null; }

# --- A tiny stand-in for the real app ----------------------------------------

# make_app <folder> <bundle id> <marker> [program] [name]: a signed app just
# real enough for the installer's checks. The marker says which copy ended up
# installed. The program is what the app "is": one that exits at once, unless a
# test needs a copy that stays running. The name is the bundle's, "Flow" unless
# given; the executable inside is called Flow either way, as in the real app.
make_app() {
  local name="${5:-Flow}"
  local app="$1/$name.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  /bin/cp "${4:-/usr/bin/true}" "$app/Contents/MacOS/Flow"
  cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$2</string>
  <key>CFBundleExecutable</key><string>Flow</string>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>9.9.9</string>
</dict></plist>
EOF
  echo "$3" > "$app/Contents/Resources/marker.txt"
  codesign --force --deep --sign - "$app" >/dev/null 2>&1
}
# In these, too, the last argument is the bundle's name, "Flow" unless given.
zip_app()   { ditto -c -k --keepParent "$1/${3:-Flow}.app" "$2"; }
marker_of() { cat "$1/${2:-Flow}.app/Contents/Resources/marker.txt" 2>/dev/null || echo "(no app)"; }
leftovers() { find "$1" -mindepth 1 -maxdepth 1 ! -name "Flow.app" ! -name "Dictate.app" | wc -l | tr -d ' '; }

# start_app <folder> [name]: runs that folder's app the way a launched app looks
# to the installer (by its full path) and prints its process id.
start_app() {
  "$1/${2:-Flow}.app/Contents/MacOS/Flow" 300 >/dev/null 2>&1 &
  local pid=$!
  sleep 0.3
  echo "$pid"
}
is_running() { [[ -n "$1" ]] && kill -0 "$1" 2>/dev/null; }
stop_app()   { [[ -z "$1" ]] || kill "$1" 2>/dev/null; }

mkdir -p "$WORK/good" "$WORK/damaged" "$WORK/other" "$WORK/old" "$WORK/elsewhere"
make_app "$WORK/good" com.matsumedia.flow new
zip_app "$WORK/good" "$WORK/good.zip"

# Damaged: changed after it was signed, as a cut-off download would be.
make_app "$WORK/damaged" com.matsumedia.flow new
echo "truncated" > "$WORK/damaged/Flow.app/Contents/Resources/marker.txt"
zip_app "$WORK/damaged" "$WORK/damaged.zip"

# Some other app that happens to be called Flow.app.
make_app "$WORK/other" com.example.something-else new
zip_app "$WORK/other" "$WORK/other.zip"

make_app "$WORK/old" com.matsumedia.flow old

# Copies that stay running until stopped.
make_app "$WORK/elsewhere" com.matsumedia.flow elsewhere /bin/sleep

# --- Stand-ins for the tools the scripts call --------------------------------

BIN="$WORK/bin"
mkdir -p "$BIN"

# curl: answers the "latest release" lookup, then "downloads" $FAKE_ZIP.
cat > "$BIN/curl" <<'EOF'
#!/bin/bash
out=""; prev=""
for arg in "$@"; do [[ "$prev" == "-o" ]] && out="$arg"; prev="$arg"; done
if [[ -n "$out" ]]; then
  /bin/cp "$FAKE_ZIP" "$out"
else
  echo '{"assets": [{"browser_download_url": "https://example.invalid/FreeFlow-9.9.9.zip"}]}'
fi
EOF

# sudo: there is nobody to type a password in a test, so it always refuses.
cat > "$BIN/sudo" <<'EOF'
#!/bin/bash
exit 1
EOF
# osascript: the installer asks a running copy to quit through this. The
# stand-in writes down what was asked and reports failure, as if the app never
# answered, so no real app is ever sent anything. With OSASCRIPT_MODE=interrupt
# it stops the installer at that moment, as Ctrl-C would.
OSASCRIPT_CALLS="$WORK/osascript-calls.log"
cat > "$BIN/osascript" <<'EOF'
#!/bin/bash
echo "$*" >> "$OSASCRIPT_CALLS"
[[ "${OSASCRIPT_MODE:-}" != "interrupt" ]] || kill -TERM "$PPID"
exit 1
EOF
chmod +x "$BIN/curl" "$BIN/sudo" "$BIN/osascript"

# open, pkill, killall: no script under test has any business starting or
# stopping a program, least of all the copy installed on this Mac. These write
# down the attempt and do nothing; the last check is that nobody tried.
BLOCKED_CALLS="$WORK/blocked-calls.log"
: > "$BLOCKED_CALLS"
for tool in open pkill killall; do
  cat > "$BIN/$tool" <<EOF
#!/bin/bash
echo "$tool \$*" >> "$BLOCKED_CALLS"
exit 0
EOF
  chmod +x "$BIN/$tool"
done

# A second tool folder whose `cp` dies halfway through copying an app (the
# only folder copy the installer makes), the way a full disk or a yanked drive
# would. Every other copy goes through untouched. With CP_MODE=nothing it fails
# before it has written anything.
BROKEN_CP="$WORK/broken-cp"
mkdir -p "$BROKEN_CP"
cat > "$BROKEN_CP/cp" <<'EOF'
#!/bin/bash
[[ "${1:-}" == "-R" ]] || exec /bin/cp "$@"
[[ "${CP_MODE:-}" != "nothing" ]] || exit 1
for last in "$@"; do :; done
mkdir -p "$last/Contents"
echo "half" > "$last/Contents/partial"
exit 1
EOF
chmod +x "$BROKEN_CP/cp"

# A third whose `mv` fails the one move that puts the new copy in place, after
# the old copy has been moved aside: the worst moment for anything to go wrong.
# With MV_MODE=interrupt it also stops the installer there, as Ctrl-C would;
# with interrupt-twice a second one arrives while the installer is cleaning up.
# Two modes interrupt elsewhere. interrupt-between: with Dictate.app already
# moved aside, as Flow.app is about to be (it notes that it saw the first one
# there). interrupt-landed: just after the new copy arrived in its place.
BROKEN_MV="$WORK/broken-mv"
mkdir -p "$BROKEN_MV"
cat > "$BROKEN_MV/mv" <<'EOF'
#!/bin/bash
if [[ "${MV_MODE:-fail}" == "interrupt-between" ]]; then
  case "${2:-}" in
    *.Flow.previous.*)
      ls -d "$(dirname "$2")"/.Dictate.previous.* > "$(dirname "$0")/already-aside" 2>/dev/null
      kill -TERM "$PPID"
      exit 1 ;;
  esac
fi
case "${1:-}" in
  *.Flow.installing.*|*.Dictate.installing.*)
    if [[ "${MV_MODE:-fail}" == "interrupt-landed" ]]; then
      /bin/mv "$@" && kill -TERM "$PPID"
      exit
    fi
    [[ "${MV_MODE:-fail}" == "fail" ]] || kill -TERM "$PPID"
    exit 1 ;;
  *.Flow.previous.*|*.Dictate.previous.*)
    # The move that puts the old copy back. An impatient second Ctrl-C lands
    # in the middle of it.
    [[ "${MV_MODE:-fail}" != "interrupt-twice" ]] || kill -TERM "$PPID"
    ;;
esac
exec /bin/mv "$@"
EOF
chmod +x "$BROKEN_MV/mv"

# A fourth whose `codesign` answers a check the way a Mac can when it has never
# seen the publisher's certificate: it won't vouch for the signer. The app is
# signed with a certificate that exists only on the publisher's Mac, so every
# other Mac is in this position.
UNKNOWN_CERT="$WORK/unknown-cert"
mkdir -p "$UNKNOWN_CERT"
cat > "$UNKNOWN_CERT/codesign" <<'EOF'
#!/bin/bash
for arg in "$@"; do
  if [[ "$arg" == "--verify" ]]; then
    for last in "$@"; do :; done
    echo "$last: CSSMERR_TP_NOT_TRUSTED" >&2
    exit 1
  fi
done
exec /usr/bin/codesign "$@"
EOF
chmod +x "$UNKNOWN_CERT/codesign"

# A fifth whose `rm` stops the installer, as Ctrl-C would, the first time it is
# asked to remove an old copy that was moved aside: just after the swap is done.
# With RM_MODE=refuse it can't remove one at all, and interrupts nothing; with
# RM_MODE=interrupt-refuse it does both.
BROKEN_RM="$WORK/broken-rm"
mkdir -p "$BROKEN_RM"
cat > "$BROKEN_RM/rm" <<'EOF'
#!/bin/bash
flag="$(dirname "$0")/already-interrupted"
for arg in "$@"; do
  [[ "$arg" == *.previous.* ]] || continue
  if [[ "${RM_MODE:-interrupt}" != "refuse" && ! -e "$flag" ]]; then
    : > "$flag"
    kill -TERM "$PPID"
    exit 1
  fi
  [[ "${RM_MODE:-interrupt}" == "interrupt" ]] || exit 1
done
exec /bin/rm "$@"
EOF
chmod +x "$BROKEN_RM/rm"

# run_install <destination folder> <zip> [extra PATH entry]
run_install() { run_install_as "$1" "$2" Flow "${3:-}"; }
# run_install_as <destination folder> <zip> <name> [extra PATH entry]
run_install_as() {
  local path="$BIN:$PATH"
  [[ -z "${4:-}" ]] || path="$4:$path"
  : > "$OSASCRIPT_CALLS"
  FAKE_ZIP="$2" FREE_FLOW_APP="$1/$3.app" FREE_FLOW_NO_LAUNCH=1 PATH="$path" \
    OSASCRIPT_CALLS="$OSASCRIPT_CALLS" bash "$ROOT/install.sh" > "$LOG" 2>&1
}
# run_install_default <apps folder> <zip>: names only the folder, so the
# installer picks the app's file name itself. An empty folder name would mean
# the real /Applications, so anything outside the work folder stops the tests.
run_install_default() {
  [[ "$1" == "$WORK"/* ]] || { echo "!! '$1' is not a test folder; stopping." >&2; exit 2; }
  : > "$OSASCRIPT_CALLS"
  env -u FREE_FLOW_APP FAKE_ZIP="$2" FREE_FLOW_APPS_DIR="$1" FREE_FLOW_NO_LAUNCH=1 \
    PATH="$BIN:$PATH" OSASCRIPT_CALLS="$OSASCRIPT_CALLS" \
    bash "$ROOT/install.sh" > "$LOG" 2>&1
}
fresh_dest() {  # fresh_dest <name> [with-old]
  local dest="$WORK/dest-$1"
  mkdir -p "$dest"
  [[ "${2:-}" != "with-old" ]] || cp -R "$WORK/old/Flow.app" "$dest/Flow.app"
  echo "$dest"
}

# What the installer says when it stops partway, and how often it said it.
SAYS_INSTALLED="The new version is installed. Open it to start using it."
SAYS_UNCHANGED="Your existing copy was not changed. Open it again to keep using it."
SAYS_LEFT="Left the old copy at"
times_said() { grep -cF -- "$1" "$LOG"; }
# said <installed> <unchanged> <left>: each was said exactly this many times.
said() { is_eq "$(times_said "$SAYS_INSTALLED") $(times_said "$SAYS_UNCHANGED") $(times_said "$SAYS_LEFT")" "$1 $2 $3"; }

# --- The folder guard ---------------------------------------------------------

echo "the folder guard"

# guard_sample <line>: a script that installs through the override, as it
# should, plus one more line. Only ever read by the guard, never run.
guard_sample() {
  printf '%s\n' '#!/bin/bash' '# Installs into /Applications.' \
    'APPS_DIR="${FREE_FLOW_APPS_DIR:-/Applications}"' "$1" > "$WORK/guard-sample.sh"
  echo "$WORK/guard-sample.sh"
}
check "a script that uses only the folder override is accepted" folder_override_ok "$(guard_sample 'rm -rf "$APPS_DIR/Flow.app"')"
check "  and /Applications beside the override is refused"      not folder_override_ok "$(guard_sample 'rm -rf "/Applications/Flow.app"')"
check "  and so is /applications in lower case"                 not folder_override_ok "$(guard_sample 'rm -rf "/applications/Flow.app"')"
check "  and so is Applications/ with no leading slash"         not folder_override_ok "$(guard_sample 'cd / && rm -rf Applications/Flow.app')"
check "  and so is unsetting the override"                      not folder_override_ok "$(guard_sample 'unset FREE_FLOW_APPS_DIR')"
check "  and so is assigning it"                                not folder_override_ok "$(guard_sample 'FREE_FLOW_APPS_DIR=""')"

# --- install.sh ---------------------------------------------------------------

echo ""
echo "install.sh"

DEST="$(fresh_dest first)"
run_install "$DEST" "$WORK/good.zip"; STATUS=$?
check "a first install succeeds"                       is_eq "$STATUS" 0
check "  and the app is in place"                      is_eq "$(marker_of "$DEST")" new
check "  and what was installed is intact"             codesign --verify --deep --strict "$DEST/Flow.app"
check "  and nothing else is left in the folder"       is_eq "$(leftovers "$DEST")" 0

DEST="$(fresh_dest replace with-old)"
run_install "$DEST" "$WORK/good.zip"; STATUS=$?
check "installing over an old copy succeeds"           is_eq "$STATUS" 0
check "  and the new copy replaced it"                 is_eq "$(marker_of "$DEST")" new
check "  and nothing else is left in the folder"       is_eq "$(leftovers "$DEST")" 0

DEST="$(fresh_dest damaged with-old)"
run_install "$DEST" "$WORK/damaged.zip"; STATUS=$?
check "a damaged download is refused"                  not is_eq "$STATUS" 0
check "  and the reason given is the damage"           grep -q "damaged or incomplete" "$LOG"
check "  and the old copy is still installed"          is_eq "$(marker_of "$DEST")" old
check "  and the old copy still runs"                  "$DEST/Flow.app/Contents/MacOS/Flow"
check "  and nothing else is left in the folder"       is_eq "$(leftovers "$DEST")" 0

DEST="$(fresh_dest unknown-cert with-old)"
run_install "$DEST" "$WORK/good.zip" "$UNKNOWN_CERT"; STATUS=$?
check "a Mac that can't vouch for the signing certificate still installs" is_eq "$STATUS" 0
check "  and the new copy is in place"                 is_eq "$(marker_of "$DEST")" new

DEST="$(fresh_dest other with-old)"
run_install "$DEST" "$WORK/other.zip"; STATUS=$?
check "a different app named Flow.app is refused"      not is_eq "$STATUS" 0
check "  and the reason given is that it's the wrong app" grep -q "isn't this app" "$LOG"
check "  and the old copy is still installed"          is_eq "$(marker_of "$DEST")" old

DEST="$(fresh_dest halfway with-old)"
run_install "$DEST" "$WORK/good.zip" "$BROKEN_CP"; STATUS=$?
check "a copy that dies halfway fails the install"     not is_eq "$STATUS" 0
check "  and it was the copy that failed, not an earlier step" grep -q "Installing Flow to" "$LOG"
check "  and the old copy is still installed"          is_eq "$(marker_of "$DEST")" old
check "  and the old copy still runs"                  "$DEST/Flow.app/Contents/MacOS/Flow"
check "  and the half-copied app is cleaned up"        is_eq "$(leftovers "$DEST")" 0

DEST="$(fresh_dest swap-fails with-old)"
export MV_MODE=fail
run_install "$DEST" "$WORK/good.zip" "$BROKEN_MV"; STATUS=$?
check "a failure at the final swap fails the install"  not is_eq "$STATUS" 0
check "  and it got as far as moving the old copy aside" grep -q "Replacing the existing install" "$LOG"
check "  and the old copy was put back"                is_eq "$(marker_of "$DEST")" old
check "  and the old copy still runs"                  "$DEST/Flow.app/Contents/MacOS/Flow"
check "  and nothing else is left in the folder"       is_eq "$(leftovers "$DEST")" 0

DEST="$(fresh_dest interrupted with-old)"
export MV_MODE=interrupt
run_install "$DEST" "$WORK/good.zip" "$BROKEN_MV"; STATUS=$?
unset MV_MODE
check "an install interrupted at the final swap stops as interrupted" is_eq "$STATUS" 130
check "  and the old copy was put back"                is_eq "$(marker_of "$DEST")" old
check "  and the old copy still runs"                  "$DEST/Flow.app/Contents/MacOS/Flow"
check "  and nothing else is left in the folder"       is_eq "$(leftovers "$DEST")" 0

DEST="$(fresh_dest interrupted-twice with-old)"
export MV_MODE=interrupt-twice
run_install "$DEST" "$WORK/good.zip" "$BROKEN_MV"; STATUS=$?
unset MV_MODE
check "a second interruption during the clean-up doesn't cut it short" is_eq "$STATUS" 130
check "  and the old copy was put back"                is_eq "$(marker_of "$DEST")" old
check "  and nothing else is left in the folder"       is_eq "$(leftovers "$DEST")" 0

DEST="$(fresh_dest failed-while-running)"
make_app "$DEST" com.matsumedia.flow old /bin/sleep
RUNNING="$(start_app "$DEST")"
run_install "$DEST" "$WORK/damaged.zip"; STATUS=$?
check "a refused download leaves a running copy running" is_running "$RUNNING"
stop_app "$RUNNING"

DEST="$(fresh_dest running)"
make_app "$DEST" com.matsumedia.flow old /bin/sleep
RUNNING="$(start_app "$DEST")"
ELSEWHERE="$(start_app "$WORK/elsewhere")"
# A copy whose location only ends the same way as the destination, the way
# ~/Applications/Flow.app ends like /Applications/Flow.app.
mkdir -p "$WORK/home$DEST"
make_app "$WORK/home$DEST" com.matsumedia.flow lookalike /bin/sleep
LOOKALIKE="$(start_app "$WORK/home$DEST")"
run_install "$DEST" "$WORK/good.zip"; STATUS=$?
check "installing over a running copy succeeds"        is_eq "$STATUS" 0
check "  and the test really had a copy running"       test -n "$RUNNING"
check "  and that copy was stopped"                    not is_running "$RUNNING"
check "  and it was asked to quit by its own location" grep -qF -- "$DEST/Flow.app" "$OSASCRIPT_CALLS"
check "  and a copy running from another folder was left alone" is_running "$ELSEWHERE"
check "  and a copy whose location only ends the same way was left alone" is_running "$LOOKALIKE"
check "  and the new copy is in place"                 is_eq "$(marker_of "$DEST")" new
stop_app "$ELSEWHERE"; stop_app "$LOOKALIKE"

# The app under its new name, Dictate, and the old Flow.app it replaces.
mkdir -p "$WORK/dictate" "$WORK/both"
make_app "$WORK/dictate" com.matsumedia.flow new /usr/bin/true Dictate
zip_app "$WORK/dictate" "$WORK/dictate.zip" Dictate
make_app "$WORK/both" com.matsumedia.flow new-dictate /usr/bin/true Dictate
make_app "$WORK/both" com.matsumedia.flow stale-flow
( cd "$WORK/both" && ditto -c -k . "$WORK/both.zip" )

DEST="$(fresh_dest dictate-fresh)"
run_install_as "$DEST" "$WORK/dictate.zip" Dictate; STATUS=$?
check "a Dictate download installs as Dictate.app"     is_eq "$STATUS $(marker_of "$DEST" Dictate)" "0 new"
check "  and nothing else is left in the folder"       is_eq "$(leftovers "$DEST")" 0
check "  and it is announced by its own name"          grep -q "Installing Dictate to" "$LOG"
check "  and the closing hint says Open Dictate"       grep -q "Open Dictate > Settings" "$LOG"

DEST="$(fresh_dest dictate-over-running-flow)"
make_app "$DEST" com.matsumedia.flow old /bin/sleep
RUNNING="$(start_app "$DEST")"
run_install_as "$DEST" "$WORK/dictate.zip" Dictate; STATUS=$?
check "Dictate replaces a running old Flow.app"        is_eq "$STATUS $(marker_of "$DEST" Dictate)" "0 new"
check "  and the old copy was stopped"                 not is_running "$RUNNING"
check "  and it was asked to quit by its own location" grep -qF -- "$DEST/Flow.app" "$OSASCRIPT_CALLS"
check "  and Flow.app is gone"                         not test -e "$DEST/Flow.app"
check "  and nothing else is left in the folder"       is_eq "$(leftovers "$DEST")" 0

DEST="$(fresh_dest dictate-over-running-dictate)"
make_app "$DEST" com.matsumedia.flow old-dictate /bin/sleep Dictate
RUNNING="$(start_app "$DEST" Dictate)"
run_install_as "$DEST" "$WORK/dictate.zip" Dictate; STATUS=$?
check "Dictate replaces a running Dictate.app, as every later update will" is_eq "$STATUS $(marker_of "$DEST" Dictate)" "0 new"
check "  and the old copy was stopped"                 not is_running "$RUNNING"
check "  and it was asked to quit by its own location" grep -qF -- "$DEST/Dictate.app" "$OSASCRIPT_CALLS"
check "  and nothing else is left in the folder"       is_eq "$(leftovers "$DEST")" 0

DEST="$(fresh_dest dictate-copy-fails)"
make_app "$DEST" com.matsumedia.flow old /bin/sleep
RUNNING="$(start_app "$DEST")"
run_install_as "$DEST" "$WORK/dictate.zip" Dictate "$BROKEN_CP"; STATUS=$?
check "a copy that fails stops the install"            not is_eq "$STATUS" 0
check "  and the running old copy was never quit"      is_running "$RUNNING"
check "  and Flow.app is untouched, with nothing left over" is_eq "$(marker_of "$DEST") $(leftovers "$DEST")" "old 0"
stop_app "$RUNNING"

DEST="$(fresh_dest dictate-beside-unrelated)"
make_app "$DEST" com.example.something-else other-old
run_install_as "$DEST" "$WORK/dictate.zip" Dictate; STATUS=$?
check "an unrelated Flow.app beside it is left alone"  is_eq "$STATUS $(marker_of "$DEST") $(marker_of "$DEST" Dictate)" "0 other-old new"
check "  and the installer says so"                    grep -q "different app" "$LOG"

DEST="$(fresh_dest dictate-over-both)"
make_app "$DEST" com.matsumedia.flow old; make_app "$DEST" com.matsumedia.flow old-dictate /usr/bin/true Dictate
run_install_as "$DEST" "$WORK/dictate.zip" Dictate; STATUS=$?
check "with both old bundles present, one Dictate.app remains" is_eq "$STATUS $(marker_of "$DEST" Dictate)" "0 new"
check "  and Flow.app is gone, with nothing left over" is_eq "$(test -e "$DEST/Flow.app"; echo $?) $(leftovers "$DEST")" "1 0"

DEST="$(fresh_dest archive-with-both)"
run_install_as "$DEST" "$WORK/both.zip" Dictate; STATUS=$?
check "a download holding both installs Dictate"       is_eq "$STATUS $(marker_of "$DEST" Dictate)" "0 new-dictate"
check "  and does not install Flow.app"                not test -e "$DEST/Flow.app"

DEST="$(fresh_dest flow-as-before)"
run_install "$DEST" "$WORK/good.zip"; STATUS=$?
check "a Flow download still installs as Flow.app"     is_eq "$STATUS $(marker_of "$DEST")" "0 new"
check "  and is not announced as Dictate"              not grep -q "Dictate" "$LOG"
check "  and its closing hint still says Dashboard"    grep -q "Dashboard > Settings" "$LOG"

DEST="$(fresh_dest flow-beside-someone-elses-dictate)"
make_app "$DEST" com.example.something-else theirs /usr/bin/true Dictate
cp -R "$DEST/Dictate.app" "$WORK/theirs-before.app"
run_install "$DEST" "$WORK/good.zip"; STATUS=$?
check "a Flow download installs beside another product's Dictate.app" is_eq "$STATUS $(marker_of "$DEST")" "0 new"
check "  which is exactly as it was"                   diff -r "$WORK/theirs-before.app" "$DEST/Dictate.app"
check "  and nothing else is left in the folder"       is_eq "$(leftovers "$DEST")" 0

DEST="$(fresh_dest flow-onto-dictate)"
make_app "$DEST" com.matsumedia.flow old-dictate /usr/bin/true Dictate
run_install "$DEST" "$WORK/good.zip"; STATUS=$?
check "a Flow download is refused where Dictate is installed" not is_eq "$STATUS" 0
check "  and says why"                                 grep -q "already installed" "$LOG"
check "  and Dictate is untouched, with no Flow.app"   is_eq "$(marker_of "$DEST" Dictate) $(test -e "$DEST/Flow.app"; echo $?) $(leftovers "$DEST")" "old-dictate 1 0"

DEST="$(fresh_dest dictate-swap-fails)"
make_app "$DEST" com.matsumedia.flow old
run_install_as "$DEST" "$WORK/dictate.zip" Dictate "$BROKEN_MV"; STATUS=$?
check "a failed swap stops the install"                not is_eq "$STATUS" 0
check "  and Flow.app is back under its own name"      is_eq "$(marker_of "$DEST")" old
check "  and no Dictate.app or leftovers remain"       is_eq "$(test -e "$DEST/Dictate.app"; echo $?) $(leftovers "$DEST")" "1 0"

DEST="$(fresh_dest dictate-interrupted-both)"
make_app "$DEST" com.matsumedia.flow old; make_app "$DEST" com.matsumedia.flow old-dictate /usr/bin/true Dictate
MV_MODE=interrupt run_install_as "$DEST" "$WORK/dictate.zip" Dictate "$BROKEN_MV"; STATUS=$?
check "an interrupted swap with two old bundles stops" is_eq "$STATUS" 130
check "  and both are back under their own names"      is_eq "$(marker_of "$DEST") $(marker_of "$DEST" Dictate)" "old old-dictate"
check "  and nothing else is left in the folder"       is_eq "$(leftovers "$DEST")" 0

DEST="$(fresh_dest dictate-interrupted-between)"
make_app "$DEST" com.matsumedia.flow old; make_app "$DEST" com.matsumedia.flow old-dictate /usr/bin/true Dictate
MV_MODE=interrupt-between run_install_as "$DEST" "$WORK/dictate.zip" Dictate "$BROKEN_MV"; STATUS=$?
check "an interruption between moving the two old bundles aside stops the install" is_eq "$STATUS" 130
check "  and it came with the first one already moved"  test -s "$BROKEN_MV/already-aside"
check "  and both are back under their own names"      is_eq "$(marker_of "$DEST") $(marker_of "$DEST" Dictate)" "old old-dictate"
check "  and nothing else is left in the folder"       is_eq "$(leftovers "$DEST")" 0

DEST="$(fresh_dest dictate-interrupted-landed)"
make_app "$DEST" com.matsumedia.flow old; make_app "$DEST" com.matsumedia.flow old-dictate /usr/bin/true Dictate
MV_MODE=interrupt-landed run_install_as "$DEST" "$WORK/dictate.zip" Dictate "$BROKEN_MV"; STATUS=$?
check "an interruption as the new app lands stops the install" is_eq "$STATUS" 130
check "  and the new app is in place"                  is_eq "$(marker_of "$DEST" Dictate)" new
check "  and no old bundle or leftover remains"        is_eq "$(test -e "$DEST/Flow.app"; echo $?) $(leftovers "$DEST")" "1 0"

DEST="$(fresh_dest dictate-interrupted-after-swap)"
make_app "$DEST" com.matsumedia.flow old
run_install_as "$DEST" "$WORK/dictate.zip" Dictate "$BROKEN_RM"; STATUS=$?
check "an interruption after the swap stops the install" is_eq "$STATUS" 130
check "  and leaves exactly one app, the new one"      is_eq "$(marker_of "$DEST" Dictate) $(test -e "$DEST/Flow.app"; echo $?) $(leftovers "$DEST")" "new 1 0"

# Where a run that stops partway says it left things. Each check counts all
# three lines, so one that shows up where it isn't true fails too.
DEST="$(fresh_dest says-clean)"
run_install_as "$DEST" "$WORK/dictate.zip" Dictate; STATUS=$?
check "a clean first install says nothing about an interruption" is_eq "$STATUS $(said 0 0 0; echo $?)" "0 0"
DEST="$(fresh_dest says-clean-update)"
make_app "$DEST" com.matsumedia.flow old /bin/sleep
RUNNING="$(start_app "$DEST")"
run_install_as "$DEST" "$WORK/dictate.zip" Dictate; STATUS=$?
check "  and neither does replacing a running copy"    is_eq "$STATUS $(said 0 0 0; echo $?)" "0 0"
stop_app "$RUNNING"

DEST="$(fresh_dest says-download-fails)"
make_app "$DEST" com.matsumedia.flow old /bin/sleep
RUNNING="$(start_app "$DEST")"
run_install_as "$DEST" "$WORK/no-such.zip" Dictate; STATUS=$?
check "a failed download stops the install"            is_eq "$STATUS $(times_said "Download failed.")" "1 1"
check "  and says nothing about the old copy, which still runs" is_eq "$(said 0 0 0; echo $?) $(is_running "$RUNNING"; echo $?)" "0 0"
stop_app "$RUNNING"

DEST="$(fresh_dest says-copy-fails)"
make_app "$DEST" com.matsumedia.flow old-dictate /bin/sleep Dictate
RUNNING="$(start_app "$DEST" Dictate)"
CP_MODE=nothing run_install_as "$DEST" "$WORK/dictate.zip" Dictate "$BROKEN_CP"; STATUS=$?
check "a copy that fails before writing anything stops the install" is_eq "$STATUS $(marker_of "$DEST" Dictate)" "1 old-dictate"
check "  and doesn't claim the new version is installed" said 0 0 0
stop_app "$RUNNING"

DEST="$(fresh_dest says-installed)"
make_app "$DEST" com.matsumedia.flow old
MV_MODE=interrupt-landed run_install_as "$DEST" "$WORK/dictate.zip" Dictate "$BROKEN_MV"; STATUS=$?
check "interrupted after the swap, it says the new version is installed" is_eq "$STATUS $(said 1 0 0; echo $?)" "130 0"

DEST="$(fresh_dest says-unchanged)"
make_app "$DEST" com.matsumedia.flow old /bin/sleep
RUNNING="$(start_app "$DEST")"
OSASCRIPT_MODE=interrupt run_install_as "$DEST" "$WORK/dictate.zip" Dictate; STATUS=$?
check "interrupted while the old copy is quitting, it says that copy was not changed" is_eq "$STATUS $(said 0 1 0; echo $?)" "130 0"
check "  which is so"                                  is_eq "$(marker_of "$DEST") $(test -e "$DEST/Dictate.app"; echo $?) $(leftovers "$DEST")" "old 1 0"
stop_app "$RUNNING"

DEST="$(fresh_dest says-put-back)"
make_app "$DEST" com.matsumedia.flow old /bin/sleep
RUNNING="$(start_app "$DEST")"
MV_MODE=interrupt run_install_as "$DEST" "$WORK/dictate.zip" Dictate "$BROKEN_MV"; STATUS=$?
check "a copy that had to be put back is said to be that, and only that" is_eq "$STATUS $(said 0 0 0; echo $?) $(times_said "Your existing copy was put back.")" "130 0 1"
stop_app "$RUNNING"

DEST="$(fresh_dest says-left)"
make_app "$DEST" com.matsumedia.flow old
rm -f "$BROKEN_RM/already-interrupted"
RM_MODE=interrupt-refuse run_install_as "$DEST" "$WORK/dictate.zip" Dictate "$BROKEN_RM"; STATUS=$?
LEFT="$(find "$DEST" -maxdepth 1 -name ".Flow.previous.*")"
check "interrupted, and unable to remove the old copy, it says so once" is_eq "$STATUS $(said 1 0 1; echo $?)" "130 0"
check "  and says where it is"                         grep -qF -- "$SAYS_LEFT ${LEFT:-nowhere} (it couldn't be removed). It is safe to delete." "$LOG"

DEST="$(fresh_dest says-left-at-the-end)"
make_app "$DEST" com.matsumedia.flow old
RM_MODE=refuse run_install_as "$DEST" "$WORK/dictate.zip" Dictate "$BROKEN_RM"; STATUS=$?
check "an install that ends well but can't remove the old copy also says so once" is_eq "$STATUS $(said 0 0 1; echo $?)" "0 0"

DEST="$(fresh_dest someone-elses-dictate)"
make_app "$DEST" com.example.something-else theirs /usr/bin/true Dictate
run_install_as "$DEST" "$WORK/dictate.zip" Dictate; STATUS=$?
check "another product's Dictate.app is never replaced" not is_eq "$STATUS" 0
check "  and it is untouched"                          is_eq "$(marker_of "$DEST" Dictate) $(leftovers "$DEST")" "theirs 0"
check "  and the installer says a different app is there, and what to do" grep -qF "A different app is already at $DEST/Dictate.app. Nothing was changed. Move or rename that app, then run this again." "$LOG"

DEST="$(fresh_dest default-name)"
run_install_default "$DEST" "$WORK/dictate.zip"; STATUS=$?
check "with no destination given, a Dictate download lands as Dictate.app" is_eq "$STATUS $(marker_of "$DEST" Dictate)" "0 new"
DEST="$(fresh_dest default-name-flow)"
run_install_default "$DEST" "$WORK/good.zip"; STATUS=$?
check "  and a Flow download lands as Flow.app"        is_eq "$STATUS $(marker_of "$DEST")" "0 new"
check "no line of the installer spells the old name"   not grep -q "Free Flow" "$ROOT/install.sh"

# --- release.sh ---------------------------------------------------------------

echo ""
echo "release.sh"

# swift: "tests" pass or fail on demand; a "build" drops a small real binary
# where build-app.sh looks for one.
cat > "$BIN/swift" <<'EOF'
#!/bin/bash
if [[ "${1:-}" == "run" ]]; then
  echo "ran the tests" >> "$RELEASE_CALLS"
  exit "${FAKE_TESTS_EXIT:-0}"
fi
out="$PWD/.build/release"
for arg in "$@"; do [[ "$arg" == "--show-bin-path" ]] && { echo "$out"; exit 0; }; done
[[ "${FAKE_BUILD_EXIT:-0}" == "0" ]] || exit "$FAKE_BUILD_EXIT"
mkdir -p "$out" && cp /usr/bin/true "$out/Flow"
EOF
# gh: records that a release was published instead of publishing one.
cat > "$BIN/gh" <<'EOF'
#!/bin/bash
echo "published: $*" >> "$RELEASE_CALLS"
EOF
# security: reports no signing certificates, so build-app.sh signs the fake
# app ad hoc. Without this the build step reaches for the real certificate in
# the keychain, and macOS stops the whole run to ask whether that is allowed.
cat > "$BIN/security" <<'EOF'
#!/bin/bash
exit 0
EOF
# hdiutil: writes down what it was asked to pack, and keeps the read-me, instead
# of making a disk image.
cat > "$BIN/hdiutil" <<'EOF'
#!/bin/bash
folder=""; prev=""
for arg in "$@"; do [[ "$prev" == "-srcfolder" ]] && folder="$arg"; prev="$arg"; done
{ echo "$*"; ls "$folder"; } >> "$HDIUTIL_CALLS"
/bin/cp "$folder/READ ME FIRST.txt" "$HDIUTIL_README"
: > "$prev"
EOF
chmod +x "$BIN/swift" "$BIN/gh" "$BIN/security" "$BIN/hdiutil"

# make_repo <name>: a scratch copy of what release.sh needs, with its own
# throwaway "origin". Sets SANDBOX, ORIGIN and RELEASE_CALLS.
make_repo() {
  SANDBOX="$WORK/repo-$1"
  ORIGIN="$WORK/origin-$1.git"
  RELEASE_CALLS="$WORK/calls-$1.log"
  : > "$RELEASE_CALLS"
  mkdir -p "$SANDBOX"
  cp -R "$ROOT/scripts" "$ROOT/Resources" "$ROOT/.gitignore" "$SANDBOX/"
  git init -q --bare "$ORIGIN"
  (
    cd "$SANDBOX" && git init -q -b main \
      && git config user.name "Test" && git config user.email "test@example.invalid" \
      && git add -A && git commit -q -m "Start" \
      && git remote add origin "$ORIGIN" && git push -q origin main
  ) >/dev/null 2>&1
}
run_release() {
  (
    cd "$SANDBOX" && RELEASE_CALLS="$RELEASE_CALLS" FAKE_TESTS_EXIT="${1:-0}" \
      FREE_FLOW_REPO="example/not-a-real-repo" PATH="$BIN:$PATH" \
      ./scripts/release.sh 9.9.9
  ) > "$LOG" 2>&1
}
tags_on_origin() {
  # Says so if the scratch origin is broken, rather than counting that as none.
  git --git-dir "$ORIGIN" rev-parse -q --verify main >/dev/null 2>&1 || { echo "no origin"; return; }
  git --git-dir "$ORIGIN" tag | wc -l | tr -d ' '
}
changes_in_repo()   { git -C "$SANDBOX" status --porcelain | wc -l | tr -d ' '; }
ahead_of_origin()   { git -C "$SANDBOX" rev-list --count origin/main..HEAD; }
files_on_origin()   { git --git-dir "$ORIGIN" ls-tree -r --name-only main; }
commits_on_origin() { git --git-dir "$ORIGIN" rev-list --count main; }
version_in_repo()   { /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$SANDBOX/Resources/Info.plist"; }

make_repo stray
ORIGINAL_VERSION="$(version_in_repo)"
echo "an api key, say" > "$SANDBOX/notes-to-self.txt"
run_release; STATUS=$?
check "a stray file in the folder stops the release"   not is_eq "$STATUS" 0
check "  and the reason given is the stray file"       grep -q "uncommitted or untracked" "$LOG"
check "  and it is never published"                    not grep -q "notes-to-self.txt" <(files_on_origin)
check "  and nothing was tagged"                       is_eq "$(tags_on_origin)" 0
check "  and no release was published"                 not grep -q "published" "$RELEASE_CALLS"
check "  and the version number was left alone"        is_eq "$(version_in_repo)" "$ORIGINAL_VERSION"

make_repo failing
run_release 1; STATUS=$?
check "failing tests stop the release"                 not is_eq "$STATUS" 0
check "  and the reason given is the tests"            grep -qi "tests failed" "$LOG"
check "  and the tests were actually run"              grep -q "ran the tests" "$RELEASE_CALLS"
check "  and nothing was tagged"                       is_eq "$(tags_on_origin)" 0
check "  and no release was published"                 not grep -q "published" "$RELEASE_CALLS"
check "  and the version number was left alone"        is_eq "$(version_in_repo)" "$ORIGINAL_VERSION"

make_repo branch
( cd "$SANDBOX" && git checkout -q -b try-something ) >/dev/null 2>&1
run_release; STATUS=$?
check "a release from a side branch is refused"        not is_eq "$STATUS" 0
check "  and the reason given is the branch"           grep -q "cut from main" "$LOG"
check "  and nothing was tagged"                       is_eq "$(tags_on_origin)" 0
check "  and no release was published"                 not grep -q "published" "$RELEASE_CALLS"
check "  and the version number was left alone"        is_eq "$(version_in_repo)" "$ORIGINAL_VERSION"

make_repo unpushed
( cd "$SANDBOX" && echo "written here, never reviewed" > local-only.txt \
    && git add local-only.txt && git commit -q -m "Local only" ) >/dev/null 2>&1
run_release; STATUS=$?
check "commits that were never pushed stop the release" not is_eq "$STATUS" 0
check "  and the reason given is that main differs from GitHub's" grep -q "not the same as" "$LOG"
check "  and they are not published by it"             not grep -q "local-only.txt" <(files_on_origin)
check "  and nothing was tagged"                       is_eq "$(tags_on_origin)" 0
check "  and no release was published"                 not grep -q "published" "$RELEASE_CALLS"
check "  and the version number was left alone"        is_eq "$(version_in_repo)" "$ORIGINAL_VERSION"

make_repo build-fails
export FAKE_BUILD_EXIT=1
run_release; STATUS=$?
unset FAKE_BUILD_EXIT
check "a failed build stops the release"               not is_eq "$STATUS" 0
check "  and nothing was tagged"                       is_eq "$(tags_on_origin)" 0
check "  and no release was published"                 not grep -q "published" "$RELEASE_CALLS"
check "  and the version number was put back"          is_eq "$(version_in_repo)" "$ORIGINAL_VERSION"
check "  and the folder is left with no changes"       is_eq "$(changes_in_repo)" 0
run_release; STATUS=$?
check "  and the next attempt goes through"            is_eq "$STATUS" 0

make_repo push-fails
printf '#!/bin/bash\nexit 1\n' > "$ORIGIN/hooks/pre-receive"; chmod +x "$ORIGIN/hooks/pre-receive"
run_release; STATUS=$?
check "a push that GitHub rejects stops the release"   not is_eq "$STATUS" 0
check "  and no release was published"                 not grep -q "published" "$RELEASE_CALLS"
check "  and no unpushed release commit is left behind" is_eq "$(ahead_of_origin)" 0
check "  and the folder is left with no changes"       is_eq "$(changes_in_repo)" 0
rm -f "$ORIGIN/hooks/pre-receive"
run_release; STATUS=$?
check "  and the next attempt goes through"            is_eq "$STATUS" 0

make_repo clean
run_release; STATUS=$?
check "a clean, passing repository releases"           is_eq "$STATUS" 0
check "  and the tests ran first"                      grep -q "ran the tests" "$RELEASE_CALLS"
check "  and the version number was stamped"           is_eq "$(version_in_repo)" 9.9.9
check "  and the release commit reached origin"        is_eq "$(commits_on_origin)" 2
check "  and that commit changed only the version file" \
  is_eq "$(git --git-dir "$ORIGIN" show --name-only --format= main)" "Resources/Info.plist"
check "  and the tag reached origin"                   is_eq "$(git --git-dir "$ORIGIN" tag)" v9.9.9
check "  and the release was published with its zip"   grep -q "published: release create v9.9.9 .*Dictate-9.9.9.zip" "$RELEASE_CALLS"
check "  and it is titled Dictate 9.9.9"               grep -q -- "--title Dictate 9.9.9" "$RELEASE_CALLS"

# --- The bundle and the release files ------------------------------------------

echo ""
echo "the bundle and release files"

check "the app is named Dictate"                 is_eq "$(plist CFBundleName)" Dictate
check "  and shows as Dictate"                   is_eq "$(plist CFBundleDisplayName)" Dictate
check "  and is version 0.4.0 or later"          at_least "$(plist CFBundleShortVersionString)" 0.4.0
check "  and build 4 or later"                   at_least "$(plist CFBundleVersion)" 4
check "  and keeps its ID and executable name"   is_eq "$(plist CFBundleIdentifier) $(plist CFBundleExecutable)" "com.matsumedia.flow Flow"
check "  and the microphone message says Dictate" grep -q "^Dictate listens" <(plist NSMicrophoneUsageDescription)

make_repo bundle
( cd "$SANDBOX" && PATH="$BIN:$PATH" ./scripts/build-app.sh release ) > "$LOG" 2>&1; STATUS=$?
BUILT="$SANDBOX/build/Dictate.app"
check "build-app.sh builds"                      is_eq "$STATUS" 0
check "  and the bundle is Dictate.app"          test -d "$BUILT"
check "  and no Flow.app is built"               not test -e "$SANDBOX/build/Flow.app"
check "  and its executable is the one its plist names" test -x "$BUILT/Contents/MacOS/$(plist CFBundleExecutable "$BUILT/Contents/Info.plist")"
check "  and it is signed"                       codesign --verify --deep "$BUILT"

V="$(plist CFBundleShortVersionString)"
( cd "$SANDBOX" && HDIUTIL_CALLS="$WORK/hdiutil.log" HDIUTIL_README="$WORK/dmg-readme.txt" PATH="$BIN:$PATH" ./scripts/package-dmg.sh ) > "$LOG" 2>&1; STATUS=$?
check "the disk image builds"                    is_eq "$STATUS" 0
check "  and is Dictate-<version>.dmg, volume Dictate" grep -q -- "-volname Dictate .*Dictate-$V.dmg" "$WORK/hdiutil.log"
check "  and holds Dictate.app, not Flow.app"    is_eq "$(grep -c -x 'Dictate\.app' "$WORK/hdiutil.log") $(grep -c -x 'Flow\.app' "$WORK/hdiutil.log")" "1 0"
check "  and its read-me says to quit Flow, then remove it" grep -qxF "1. If Flow is in your Applications folder, quit it from its menu bar icon, then move it to the Trash." "$WORK/dmg-readme.txt"
check "  and its read-me is headed Dictate"      is_eq "$(head -1 "$WORK/dmg-readme.txt")" Dictate

APPS="$WORK/apps-own"; mkdir -p "$APPS"; make_app "$APPS" com.matsumedia.flow old
( cd "$SANDBOX" && FREE_FLOW_APPS_DIR="$APPS" PATH="$BIN:$PATH" ./scripts/build-app.sh release --install ) > "$LOG" 2>&1
check "--install puts Dictate.app in the apps folder"   test -d "$APPS/Dictate.app"
check "  and removes the old Flow.app that is this app" not test -e "$APPS/Flow.app"
touch "$APPS/Dictate.app/Contents/from-the-last-install"
( cd "$SANDBOX" && FREE_FLOW_APPS_DIR="$APPS" PATH="$BIN:$PATH" ./scripts/build-app.sh release --install ) > "$LOG" 2>&1; STATUS=$?
check "--install over our own Dictate.app succeeds"     is_eq "$STATUS" 0
check "  and it is the only app in the folder"          is_eq "$(ls "$APPS")" Dictate.app
check "  and nothing of the last copy is left in it"    not test -e "$APPS/Dictate.app/Contents/from-the-last-install"
APPS="$WORK/apps-other"; mkdir -p "$APPS"; make_app "$APPS" com.example.something-else other-old
( cd "$SANDBOX" && FREE_FLOW_APPS_DIR="$APPS" PATH="$BIN:$PATH" ./scripts/build-app.sh release --install ) > "$LOG" 2>&1
check "  and leaves an unrelated Flow.app alone"        is_eq "$(marker_of "$APPS") $(test -d "$APPS/Dictate.app"; echo $?)" "other-old 0"
APPS="$WORK/apps-theirs"; mkdir -p "$APPS"; make_app "$APPS" com.example.something-else theirs /usr/bin/true Dictate
( cd "$SANDBOX" && FREE_FLOW_APPS_DIR="$APPS" PATH="$BIN:$PATH" ./scripts/build-app.sh release --install ) > "$LOG" 2>&1; STATUS=$?
check "  and refuses to replace another product's Dictate.app" not is_eq "$STATUS" 0
check "  which is left untouched"                       is_eq "$(marker_of "$APPS" Dictate)" theirs
check "  and the reason given is the different app"     grep -q "A different app is already at" "$LOG"

check "update.sh quits the app by its ID"        grep -q 'application id "com.matsumedia.flow"' "$ROOT/scripts/update.sh"
check "  and opens Dictate.app"                  grep -q "open /Applications/Dictate.app" "$ROOT/scripts/update.sh"
check "  and no longer names Flow.app"           not grep -q "Flow\.app" "$ROOT/scripts/update.sh"
check "notarize.sh uses the Dictate disk image"  grep -qF 'Dictate-$VERSION.dmg' "$ROOT/scripts/notarize.sh"
check "reset-tcc.sh tells people about Dictate"  is_eq "$(grep -c '^echo.*Flow' "$ROOT/scripts/reset-tcc.sh")" 0
check "no script names the old archive"          not grep -rq "FreeFlow-" "$ROOT/scripts" --include="*.sh" --exclude="test-scripts.sh"

# --- The pages people read ----------------------------------------------------

echo ""
echo "the pages"

check "the install page says Dictate"                  grep -q "<h1>Dictate</h1>" "$ROOT/docs/index.html"
check "  and its title does too"                       grep -q "<title>Dictate" "$ROOT/docs/index.html"
check "the README is headed Dictate"                   is_eq "$(head -1 "$ROOT/README.md")" "# Dictate"
check "  and says where it installs"                   grep -q "/Applications/Dictate.app" "$ROOT/README.md"
check "neither spells the old name"                    not grep -q -E "Free Flow|FreeFlow-|Flow\.app" "$ROOT/docs/index.html" "$ROOT/README.md"
check "  or the old screen names"                      not grep -q -E "Dashboard|Dictionary" "$ROOT/docs/index.html" "$ROOT/README.md"
check "  or call the app plain Flow"                   is_eq "$(grep -w "Flow" "$ROOT/docs/index.html" "$ROOT/README.md" | grep -c -v -E "Wispr Flow|Sources/Flow|Matsu Flow Dev|used to be called Flow")" 0

# --- Nothing real was started or stopped ---------------------------------------

echo ""
check "no script under test tried to open or stop a program" not test -s "$BLOCKED_CALLS"

# --- Summary -------------------------------------------------------------------

echo ""
TOTAL=$((PASSED + ${#FAILED[@]}))
if [[ ${#FAILED[@]} -eq 0 ]]; then
  echo "$PASSED/$TOTAL script checks passed."
  exit 0
fi
echo "$PASSED/$TOTAL passed — ${#FAILED[@]} FAILED"
exit 1

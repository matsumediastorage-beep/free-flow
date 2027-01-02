#!/bin/bash
# Builds Dictate.app from the SwiftPM package.
#
# No Xcode required — this assembles the bundle by hand from the CLT toolchain.
#
#   ./scripts/build-app.sh          debug build into ./build
#   ./scripts/build-app.sh release  release build
#   ./scripts/build-app.sh release --install   also copy to /Applications
#
# TCC note: macOS ties Accessibility/Mic grants to the bundle ID and the code
# signature, not to the app's name or its path on disk (they survived the move
# to Dictate.app in 0.4.0). Run ./scripts/make-signing-cert.sh once so rebuilds
# keep their permissions.

set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"

CONFIG="${1:-debug}"
INSTALL=false
for arg in "$@"; do
  [[ "$arg" == "--install" ]] && INSTALL=true
done

# The SwiftPM product, and so the program inside the bundle, is still "Flow".
# Only the bundle around it is called Dictate.
PRODUCT="Flow"
APP_NAME="Dictate"
BUNDLE="$ROOT/build/$APP_NAME.app"
# Where --install puts it. The override is for the tests, which must never
# touch the real folder.
APPS_DIR="${FREE_FLOW_APPS_DIR:-/Applications}"
# Still "Matsu Flow Dev" after the rename to Dictate, on purpose: macOS ties
# permission grants to the code signature, so minting a differently-named
# certificate would make every existing install forget its permissions.
IDENTITY_NAME="Matsu Flow Dev"

echo "==> Building ($CONFIG)"
# -gnone: SwiftPM emits DWARF debug info even for release builds, which is dead
#   weight in a shipped binary. Debug builds keep it.
# -Osize: optimise for size rather than speed. Worth 18% of the binary, and the
#   latency-critical work is CoreML inference and one RMS loop over 1024
#   samples — neither is sensitive to how aggressively Swift inlines.
SWIFT_FLAGS=()
[[ "$CONFIG" == "release" ]] && SWIFT_FLAGS=(-Xswiftc -gnone -Xswiftc -Osize)

# ${SWIFT_FLAGS[@]+...}: the bash that ships with macOS (3.2) treats an empty
# array as unset under `set -u`, which stopped every debug build right here.
swift build -c "$CONFIG" --product "$PRODUCT" ${SWIFT_FLAGS[@]+"${SWIFT_FLAGS[@]}"}
BIN_PATH="$(swift build -c "$CONFIG" --product "$PRODUCT" ${SWIFT_FLAGS[@]+"${SWIFT_FLAGS[@]}"} --show-bin-path)/$PRODUCT"

if [[ ! -x "$BIN_PATH" ]]; then
  echo "!! Build produced no binary at $BIN_PATH" >&2
  exit 1
fi

echo "==> Assembling $APP_NAME.app"
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$BUNDLE/Contents/MacOS/$PRODUCT"

# Strip the release binary — 8.6MB to 4.4MB, about half the app.
#
# Must happen BEFORE signing: strip rewrites the Mach-O and would otherwise
# invalidate the signature, which on this app means macOS forgetting every
# permission grant.
#
# The cost is that crash reports come back unsymbolicated. Keep the unstripped
# binary next to the bundle so a crash can still be read:
#   atos -o build/Flow.unstripped -arch arm64 -l <load address> <address>
if [[ "$CONFIG" == "release" ]]; then
  cp "$BIN_PATH" "$ROOT/build/$PRODUCT.unstripped"
  BEFORE="$(stat -f%z "$BUNDLE/Contents/MacOS/$PRODUCT")"
  strip -rSTx "$BUNDLE/Contents/MacOS/$PRODUCT" 2>/dev/null
  AFTER="$(stat -f%z "$BUNDLE/Contents/MacOS/$PRODUCT")"
  echo "==> Stripped: $((BEFORE / 1024))K -> $((AFTER / 1024))K"
fi
cp "$ROOT/Resources/Info.plist" "$BUNDLE/Contents/Info.plist"

# Bundled resources (app icon, etc.) if any exist.
if compgen -G "$ROOT/Resources/*.icns" > /dev/null; then
  cp "$ROOT/Resources/"*.icns "$BUNDLE/Contents/Resources/"
fi

# SwiftPM emits resource bundles for dependencies that ship them; they must sit
# next to the executable or the app will fault at runtime looking for them.
BIN_DIR="$(dirname "$BIN_PATH")"
if compgen -G "$BIN_DIR/*.bundle" > /dev/null; then
  cp -R "$BIN_DIR/"*.bundle "$BUNDLE/Contents/Resources/"
fi

echo "==> Signing"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$IDENTITY_NAME"; then
  echo "    using stable identity: $IDENTITY_NAME"
  codesign --force --deep --sign "$IDENTITY_NAME" "$BUNDLE"
else
  echo "    !! No '$IDENTITY_NAME' identity found — falling back to ad-hoc."
  echo "       Permissions will reset on EVERY rebuild."
  echo "       Fix once with: ./scripts/make-signing-cert.sh"
  codesign --force --deep --sign - "$BUNDLE"
fi

# is_this_app <bundle>: whether an installed app is this one, whatever it is
# called on disk.
is_this_app() {
  local id
  id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true)"
  [[ "$id" == "com.matsumedia.flow" ]]
}

if $INSTALL; then
  DEST="$APPS_DIR/$APP_NAME.app"
  # Dictate is a common name. Never replace somebody else's app.
  if [[ -e "$DEST" ]] && ! is_this_app "$DEST"; then
    echo "!! A different app is already at $DEST. Nothing was installed." >&2
    exit 1
  fi
  echo "==> Installing to $APPS_DIR"
  rm -rf "$DEST"
  cp -R "$BUNDLE" "$DEST"
  echo "    $DEST"
  # Before 0.4.0 this app was Flow.app. Two copies would both listen for the
  # dictation key, so the old one goes, unless it is some other Flow.
  if is_this_app "$APPS_DIR/Flow.app"; then
    rm -rf "$APPS_DIR/Flow.app"
    echo "    removed the old $APPS_DIR/Flow.app"
  fi
fi

echo "==> Done: $BUNDLE"

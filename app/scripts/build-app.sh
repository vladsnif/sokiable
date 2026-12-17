#!/bin/zsh
# Builds Sokiable.app, installs it to ~/Applications and puts the dictionary in Application Support.
#   app/scripts/build-app.sh            # build + install
#   app/scripts/build-app.sh --run      # ... and (re)launch
set -euo pipefail
HERE="${0:A:h}"
APP_DIR="${HERE:h}"
ROOT="${APP_DIR:h}"
DEST="$HOME/Applications/Sokiable.app"
SUPPORT="$HOME/Library/Application Support/Sokiable"

cd "$APP_DIR"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/Sokiable"

# Remember whether it was running, so a rebuild doesn't leave the user without the app.
WAS_RUNNING=0
pgrep -x Sokiable >/dev/null && WAS_RUNNING=1
pkill -x Sokiable 2>/dev/null || true
rm -rf "$DEST"
mkdir -p "$DEST/Contents/MacOS" "$DEST/Contents/Resources"
cp "$BIN" "$DEST/Contents/MacOS/Sokiable"
cp Resources/Info.plist "$DEST/Contents/Info.plist"
cp Resources/AppIcon.icns "$DEST/Contents/Resources/AppIcon.icns"
# Sign with a real certificate when there is one: macOS then ties Accessibility / Screen Recording
# to "this identifier + this certificate", so permissions survive rebuilds. An ad-hoc signature
# is tied to the binary's hash instead, and every rebuild silently invalidates the permissions.
IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')"
if [[ -n "$IDENTITY" ]]; then
  codesign --force --options runtime --sign "$IDENTITY" --identifier local.sokiable.app "$DEST"
  echo "Signed with: $IDENTITY"
else
  codesign --force --options runtime --sign - --identifier local.sokiable.app "$DEST"
  echo "WARNING: ad-hoc signature — macOS permissions will need re-granting after every rebuild" >&2
fi

if [[ ! -f "$ROOT/data/dict.sqlite" && ! -f "$SUPPORT/dict.sqlite" ]]; then
  echo "No dictionary yet: run scripts/fetch-dict.sh first" >&2
  exit 1
fi
mkdir -p "$SUPPORT"
if [[ -f "$ROOT/data/dict.sqlite" ]] && [[ ! -f "$SUPPORT/dict.sqlite" || "$ROOT/data/dict.sqlite" -nt "$SUPPORT/dict.sqlite" ]]; then
  cp -c "$ROOT/data/dict.sqlite" "$SUPPORT/dict.sqlite" 2>/dev/null || cp "$ROOT/data/dict.sqlite" "$SUPPORT/dict.sqlite"
fi

# Register the Services menu entries.
/System/Library/CoreServices/pbs -update || true
echo "Installed $DEST"

if [[ "${1:-}" == "--run" || $WAS_RUNNING == 1 ]]; then
  open "$DEST"
fi

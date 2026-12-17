#!/bin/zsh
# Builds Sokiable.app, installs it to ~/Applications and puts the dictionary in Application Support.
#   app/scripts/build-app.sh            # build + install
#   app/scripts/build-app.sh --run      # ... and (re)launch
#   app/scripts/build-app.sh --package <dir>   # only build and sign <dir>/Sokiable.app (CI, releases):
#                                              # no install, the running app is left alone
#   SOKIABLE_BUNDLE_DICT=<dict.sqlite>         # put this dictionary inside the app (releases)
set -euo pipefail
HERE="${0:A:h}"
APP_DIR="${HERE:h}"
ROOT="${APP_DIR:h}"
PACKAGE_DIR=""
if [[ "${1:-}" == "--package" ]]; then
  PACKAGE_DIR="${${2:?usage: build-app.sh --package <dir>}:a}"
  mkdir -p "$PACKAGE_DIR"
fi
DEST="$HOME/Applications/Sokiable.app"
[[ -n "$PACKAGE_DIR" ]] && DEST="$PACKAGE_DIR/Sokiable.app"
SUPPORT="$HOME/Library/Application Support/Sokiable"

cd "$APP_DIR"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/Sokiable"

# Remember whether it was running, so a rebuild doesn't leave the user without the app.
WAS_RUNNING=0
if [[ -z "$PACKAGE_DIR" ]]; then
  pgrep -x Sokiable >/dev/null && WAS_RUNNING=1
  pkill -x Sokiable 2>/dev/null || true
fi
rm -rf "$DEST"
mkdir -p "$DEST/Contents/MacOS" "$DEST/Contents/Resources"
cp "$BIN" "$DEST/Contents/MacOS/Sokiable"
cp Resources/Info.plist "$DEST/Contents/Info.plist"
cp Resources/AppIcon.icns "$DEST/Contents/Resources/AppIcon.icns"
# Releases ship the dictionary inside the app (the app prefers a user copy in Application Support).
# It is signed with the bundle, so it cannot be swapped without breaking the signature.
if [[ -n "${SOKIABLE_BUNDLE_DICT:-}" ]]; then
  cp "$SOKIABLE_BUNDLE_DICT" "$DEST/Contents/Resources/dict.sqlite"
  cp "$ROOT/DATA_LICENSE.md" "$DEST/Contents/Resources/DATA_LICENSE.md"
fi
# Sign with a fixed certificate when there is one: macOS then ties Accessibility / Screen Recording
# to "this identifier + this certificate", so permissions survive rebuilds. An ad-hoc signature
# is tied to the binary's hash instead, and every rebuild silently invalidates the permissions.
# Order: SOKIABLE_SIGN_IDENTITY, then Apple Development / Developer ID Application, then the free
# self-signed "Sokiable Self-Signed" (scripts/make-signing-cert.sh), then ad-hoc.
# SOKIABLE_KEYCHAIN limits the search (and the signing) to one keychain file.
KC_ARGS=()
[[ -n "${SOKIABLE_KEYCHAIN:-}" ]] && KC_ARGS=("$SOKIABLE_KEYCHAIN")
IDENTITY="${SOKIABLE_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -v -p codesigning "${KC_ARGS[@]}" 2>/dev/null \
    | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')"
fi
if [[ -z "$IDENTITY" ]]; then
  # No -v: a self-signed certificate is reported as "not trusted", but codesign can still use it.
  # By SHA-1 hash, not by name: the name can exist in more than one keychain.
  IDENTITY="$(security find-identity -p codesigning "${KC_ARGS[@]}" 2>/dev/null \
    | awk '/"Sokiable Self-Signed"/ {print $2; exit}')"
fi
SIGN_KC=()
[[ -n "${SOKIABLE_KEYCHAIN:-}" ]] && SIGN_KC=(--keychain "$SOKIABLE_KEYCHAIN")
if [[ -n "$IDENTITY" ]]; then
  codesign --force --options runtime --sign "$IDENTITY" "${SIGN_KC[@]}" --identifier local.sokiable.app "$DEST"
  echo "Signed with: $IDENTITY"
else
  codesign --force --options runtime --sign - --identifier local.sokiable.app "$DEST"
  echo "WARNING: ad-hoc signature: macOS permissions will need re-granting after every rebuild." >&2
  echo "         Run scripts/make-signing-cert.sh once (free, local) to keep them." >&2
fi

if [[ -n "$PACKAGE_DIR" ]]; then
  echo "Packaged $DEST"
  exit 0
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

#!/bin/zsh
# Re-renders app/docs/demo.gif from the installed app's real panels.
# Needs ~/Applications/Sokiable.app (app/scripts/build-app.sh) and the dictionary.
set -euo pipefail
ROOT="${0:A:h:h}"
BIN="$HOME/Applications/Sokiable.app/Contents/MacOS/Sokiable"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

"$BIN" --lang uk --snapshot "$TMP/word.png" "postpone"
"$BIN" --lang uk --snapshot "$TMP/sentence.png" "She gave up smoking last year." \
  "Торік вона кинула палити."
swift "$ROOT/scripts/make-demo-gif.swift" "$ROOT/app/docs/demo.gif" "$TMP/word.png" "$TMP/sentence.png"

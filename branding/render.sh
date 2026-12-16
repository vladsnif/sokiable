#!/bin/zsh
# Renders the brand assets from the HTML sources in this folder with headless Google Chrome
# (fonts come from Google Fonts, so the network is needed once):
#   branding/icon.html   -> app/Resources/AppIcon.icns
#   branding/banner.html -> docs/banner.png (2x, for the README)
set -euo pipefail
HERE="${0:A:h}"
ROOT="${HERE:h}"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

shot() {  # shot <html> <width> <height> <scale> <out.png>
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --no-first-run \
    --user-data-dir="$TMP/profile" --default-background-color=00000000 \
    --virtual-time-budget=8000 --window-size="$2,$3" --force-device-scale-factor="$4" \
    --screenshot="$5" "file://$1" >/dev/null 2>&1
}

# App icon: one 1024 px render, downscaled into every size macOS asks for.
shot "$HERE/icon.html" 1024 1024 1 "$TMP/icon-1024.png"
SET="$TMP/AppIcon.iconset"
mkdir -p "$SET"
for size in 16 32 128 256 512; do
  sips -z $size $size "$TMP/icon-1024.png" --out "$SET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$TMP/icon-1024.png" --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$ROOT/app/Resources/AppIcon.icns"
cp "$TMP/icon-1024.png" "$HERE/icon-1024.png"

# README banner.
shot "$HERE/banner.html" 1280 640 2 "$ROOT/docs/banner.png"

echo "Wrote app/Resources/AppIcon.icns, branding/icon-1024.png, docs/banner.png"

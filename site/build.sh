#!/bin/sh
# Assembles the website into _site/: the page plus screenshots and the banner kept elsewhere in the repo.
#   site/build.sh            # then open _site/index.html, or: python3 -m http.server -d _site
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/_site"
rm -rf "$OUT"
mkdir -p "$OUT/img"
cp "$ROOT/site/index.html" "$OUT/"
cp "$ROOT"/site/img/* "$OUT/img/"
cp "$ROOT"/app/docs/demo.gif "$ROOT"/app/docs/panel-*.png "$ROOT/docs/banner.png" "$OUT/img/"
touch "$OUT/.nojekyll"
echo "Built $OUT"

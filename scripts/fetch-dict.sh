#!/bin/zsh
# Downloads the English Wiktionary extract (~530 MB) and builds data/dict.sqlite (~340 MB, ~40 s).
# Data: Wiktionary via kaikki.org, CC BY-SA 4.0 (see DATA_LICENSE.md).
set -euo pipefail
ROOT="${0:A:h:h}"
URL="https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl.gz"
RAW="$ROOT/data/raw/en.jsonl.gz"

mkdir -p "$ROOT/data/raw"
if [[ ! -f "$RAW" ]]; then
  echo "Downloading $URL"
  curl -fL --progress-bar -o "$RAW.part" "$URL"
  mv "$RAW.part" "$RAW"
fi
python3 -I "$ROOT/importer/build_dict.py" "$RAW" "$ROOT/data/dict.sqlite"

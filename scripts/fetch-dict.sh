#!/bin/zsh
# Downloads the English Wiktionary extract (~530 MB) and builds data/dict.sqlite (~340 MB, ~40 s).
# Data: Wiktionary via kaikki.org, CC BY-SA 4.0 (see DATA_LICENSE.md).
#
# The dump changes whenever kaikki.org republishes it, so a checksum cannot be pinned in the repo. Instead:
#  - https only (also across redirects), TLS 1.2+;
#  - the file must be valid gzip and between MIN_BYTES and MAX_BYTES;
#  - its SHA-256 is printed and stored in the database (meta table) so a build can be reproduced;
#  - SOKIABLE_DICT_SHA256=<hex> makes the script refuse a file with a different hash.
# Overrides: SOKIABLE_DICT_URL (https only), SOKIABLE_DICT_MIN_BYTES / SOKIABLE_DICT_MAX_BYTES (mainly for tests).
set -euo pipefail
ROOT="${0:A:h:h}"
URL="${SOKIABLE_DICT_URL:-https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl.gz}"
MIN_BYTES="${SOKIABLE_DICT_MIN_BYTES:-300000000}"   # the dump is about 530 MB; this leaves room for it to shrink
MAX_BYTES="${SOKIABLE_DICT_MAX_BYTES:-3000000000}"
RAW="$ROOT/data/raw/en.jsonl.gz"

if [[ "$URL" != https://* ]]; then
  echo "error: SOKIABLE_DICT_URL must start with https://" >&2
  exit 1
fi

sha256_of() { if command -v shasum >/dev/null; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi }

# Checks size, gzip integrity and the optional pinned hash. Prints the SHA-256 on success.
verify() {
  local f="$1" size sum
  size=$(wc -c < "$f" | tr -d ' ')
  if (( size < MIN_BYTES || size > MAX_BYTES )); then
    echo "error: $f is $size bytes, expected between $MIN_BYTES and $MAX_BYTES" >&2
    return 1
  fi
  if ! gzip -t "$f" 2>/dev/null; then
    echo "error: $f is not a valid gzip file" >&2
    return 1
  fi
  sum=$(sha256_of "$f")
  if [[ -n "${SOKIABLE_DICT_SHA256:-}" && "${SOKIABLE_DICT_SHA256:l}" != "$sum" ]]; then
    echo "error: SHA-256 mismatch: got $sum, expected ${SOKIABLE_DICT_SHA256:l}" >&2
    return 1
  fi
  echo "$sum"
}

mkdir -p "$ROOT/data/raw"
if [[ ! -f "$RAW" ]]; then
  echo "Downloading $URL"
  rm -f "$RAW.part"
  curl -fL --proto '=https' --proto-redir '=https' --tlsv1.2 --max-redirs 5 --progress-bar -o "$RAW.part" "$URL"
  if ! SUM=$(verify "$RAW.part"); then
    rm -f "$RAW.part"
    exit 1
  fi
  mv "$RAW.part" "$RAW"
else
  SUM=$(verify "$RAW") || exit 1
fi
echo "SHA-256 of the dump: $SUM"
python3 -I "$ROOT/importer/build_dict.py" "$RAW" "$ROOT/data/dict.sqlite" --source-sha256 "$SUM"

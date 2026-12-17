#!/usr/bin/env python3
"""Build dict.sqlite (English -> many languages) from the kaikki.org English Wiktionary dump.

Usage: python3 -I importer/build_dict.py data/raw/en.jsonl.gz data/dict.sqlite [--langs uk,de,fr|all]

Tables
  entries(id, word, word_lc, pos, ipa, is_phrase)
  senses(id, entry_id, idx, gloss, tags, example, form_of)
  translations(id, entry_id, sense_id, sense_hint, lang, word, tags)  -- lang: Wiktionary code (uk, de, cmn…)
  forms(form_lc, entry_id, tags)  -- inflected form -> entry ("went" -> go)
"""

import argparse
import gzip
import json
import os
import re
import sqlite3
import time

SKIP_POS = {
    "name",
    "character",
    "symbol",
    "punct",
    "romanization",
    "prefix",
    "suffix",
    "infix",
    "interfix",
    "circumfix",
    "affix",
}
SKIP_SENSE_TAGS = {"obsolete", "archaic", "rare"}  # keep dictionary lean for a learner
SPELLING_OF = re.compile(r"\bspelling of ([A-Za-z][A-Za-z' -]*?)\.?$")
# Translation languages kept by default: the most covered in English Wiktionary that
# Apple Translation also supports. `--langs all` keeps every language (much bigger file).
DEFAULT_LANGS = "uk,de,es,fr,it,pt,pl,nl,sv,cs,tr,ru,cmn,ja,ko,ar,hi,el,ro,he,da,fi,hu,id,vi"
MAX_SENSES = 12
MAX_GLOSS = 400
MAX_EXAMPLE = 300

SCHEMA = """
PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF;
CREATE TABLE entries(id INTEGER PRIMARY KEY, word TEXT, word_lc TEXT, pos TEXT, ipa TEXT, is_phrase INTEGER);
CREATE TABLE senses(
    id INTEGER PRIMARY KEY, entry_id INTEGER, idx INTEGER, gloss TEXT, tags TEXT, example TEXT, form_of TEXT
);
CREATE TABLE translations(
    id INTEGER PRIMARY KEY, entry_id INTEGER, sense_id INTEGER, sense_hint TEXT, lang TEXT, word TEXT, tags TEXT
);
CREATE TABLE forms(form_lc TEXT, entry_id INTEGER, tags TEXT);
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);
"""
INDEXES = """
CREATE INDEX ix_entries_word ON entries(word_lc);
CREATE INDEX ix_senses_entry ON senses(entry_id);
CREATE INDEX ix_tr_entry ON translations(entry_id, lang);
CREATE INDEX ix_forms ON forms(form_lc);
"""


def best_example(examples: list):
    """A short, modern usage example: Wiktionary's own examples before book quotations,
    nothing with the long s (ſ) of 17th–18th-century prints, nothing over ~160 chars."""
    ok = [x for x in examples if x.get("text") and "ſ" not in x["text"] and len(x["text"]) <= 160]
    ok.sort(key=lambda x: (x.get("type") == "quotation", len(x["text"]) > 100))
    return ok[0]["text"] if ok else None


LANGS: set = set()  # filled in main(); empty = every language


def tr_lang(t: dict):
    """The translation's language code if it is one we keep, else None."""
    code = t.get("lang_code") or t.get("code")
    if not code or not t.get("word"):
        return None
    return code if not LANGS or code in LANGS else None


def first_ipa(e: dict):
    for s in e.get("sounds", []):
        if "ipa" in s and ("US" in s.get("tags", []) or "General-American" in s.get("tags", [])):
            return s["ipa"]
    for s in e.get("sounds", []):
        if "ipa" in s:
            return s["ipa"]
    return None


def main(src: str, dst: str, langs: str, src_sha256: str = "") -> None:
    LANGS.update(() if langs == "all" else langs.split(","))
    tmp = dst + ".part"  # build next to the target, swap in only when complete
    if os.path.exists(tmp):
        os.remove(tmp)
    db = sqlite3.connect(tmp)
    db.executescript(SCHEMA)
    cur = db.cursor()
    n_in = n_entries = n_tr = 0
    t0 = time.time()
    with gzip.open(src, "rt", encoding="utf-8", errors="replace") as f:
        for line in f:
            n_in += 1
            try:
                e = json.loads(line)
            except json.JSONDecodeError:
                continue
            # A valid JSON line that is not an entry object, or has no headword, must not abort the build.
            if not isinstance(e, dict) or not isinstance(e.get("word"), str) or not e["word"]:
                continue
            if e.get("lang_code") != "en" or e.get("pos") in SKIP_POS:
                continue
            word = e["word"]
            senses_in = e.get("senses", [])

            # Collect translations (top-level + per-sense) first: decides what we keep.
            top = [t for t in e.get("translations", []) if tr_lang(t)]
            any_tr = bool(top) or any(tr_lang(t) for s in senses_in for t in s.get("translations", []))

            kept = []
            for s in senses_in:
                tags = set(s.get("tags", []))
                gl = s.get("glosses") or s.get("raw_glosses")
                if not gl:
                    continue
                if tags & SKIP_SENSE_TAGS and not any(tr_lang(t) for t in s.get("translations", [])):
                    continue
                kept.append(s)
            if not kept and not any_tr:
                continue

            cur.execute(
                "INSERT INTO entries(word, word_lc, pos, ipa, is_phrase) VALUES(?,?,?,?,?)",
                (word, word.lower(), e.get("pos"), first_ipa(e), int(" " in word.strip())),
            )
            eid = cur.lastrowid
            n_entries += 1

            for i, s in enumerate(kept[:MAX_SENSES]):
                gloss = "; ".join(s.get("glosses") or s.get("raw_glosses"))[:MAX_GLOSS]
                ex = best_example(s.get("examples", []))
                fo = s.get("form_of") or s.get("alt_of")
                fo_word = fo[0].get("word") if fo else None
                if not fo_word:  # "British standard spelling of colorful." has no structured link
                    m = SPELLING_OF.search(gloss)
                    fo_word = m.group(1) if m else None
                cur.execute(
                    "INSERT INTO senses(entry_id, idx, gloss, tags, example, form_of) VALUES(?,?,?,?,?,?)",
                    (eid, i, gloss, ",".join(s.get("tags", [])) or None, ex[:MAX_EXAMPLE] if ex else None, fo_word),
                )
                sid = cur.lastrowid
                for t in s.get("translations", []):
                    if lang := tr_lang(t):
                        cur.execute(
                            "INSERT INTO translations(entry_id, sense_id, sense_hint, lang, word, tags) "
                            "VALUES(?,?,?,?,?,?)",
                            (eid, sid, t.get("sense"), lang, t["word"], ",".join(t.get("tags", [])) or None),
                        )
                        n_tr += 1
                if fo_word:  # "went" (form of go) -> map form to lemma entry later via forms table
                    cur.execute(
                        "INSERT INTO forms(form_lc, entry_id, tags) VALUES(?,?,?)",
                        (word.lower(), eid, "form_of:" + fo_word),
                    )

            for t in top:
                cur.execute(
                    "INSERT INTO translations(entry_id, sense_id, sense_hint, lang, word, tags) VALUES(?,?,?,?,?,?)",
                    (eid, None, t.get("sense"), tr_lang(t), t["word"], ",".join(t.get("tags", [])) or None),
                )
                n_tr += 1

            for fm in e.get("forms", []):
                form = fm.get("form")
                ftags = fm.get("tags", [])
                if not form or form == word or "table-tags" in ftags or "inflection-template" in ftags:
                    continue
                cur.execute(
                    "INSERT INTO forms(form_lc, entry_id, tags) VALUES(?,?,?)",
                    (form.lower(), eid, ",".join(ftags) or None),
                )

            if n_in % 100000 == 0:
                print(
                    f"{n_in:>9} read  {n_entries:>8} kept  {n_tr:>8} translations  {time.time()-t0:5.0f}s", flush=True
                )

    print("indexing...", flush=True)
    db.executescript(INDEXES)
    db.execute("INSERT INTO meta VALUES('source','kaikki.org English Wiktionary (CC BY-SA 4.0)')")
    db.execute("INSERT INTO meta VALUES('built',?)", (time.strftime("%Y-%m-%d"),))
    db.execute("INSERT INTO meta VALUES('schema','2')")
    if src_sha256:  # lets a build be compared with the exact dump it came from
        db.execute("INSERT INTO meta VALUES('source_sha256',?)", (src_sha256,))
    langs = [r[0] for r in db.execute("SELECT DISTINCT lang FROM translations ORDER BY lang")]
    db.execute("INSERT INTO meta VALUES('langs',?)", (",".join(langs),))
    db.commit()
    db.execute("VACUUM")
    db.close()
    os.replace(tmp, dst)
    print(f"done: {n_in} read, {n_entries} entries, {n_tr} translations, {time.time()-t0:.0f}s")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--source-sha256", default="", help="SHA-256 of src, recorded in the meta table")
    ap.add_argument("--langs", default=DEFAULT_LANGS, help="comma-separated Wiktionary codes, or 'all'")
    a = ap.parse_args()
    main(a.src, a.dst, a.langs, a.source_sha256)

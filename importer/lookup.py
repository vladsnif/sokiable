#!/usr/bin/env python3
"""Prototype of the app's offline pipeline: break a sentence into lexemes and look them up.

Usage: python3 -I importer/lookup.py data/dict.sqlite "She gave up smoking after she broke the ice."
       python3 -I importer/lookup.py data/dict.sqlite --stats sentences.txt

(The macOS app will use NLTagger for lemmas; here the dictionary's own forms table stands in.)
"""

import re
import sqlite3
import sys

TOKEN = re.compile(r"[A-Za-z]+(?:['’-][A-Za-z]+)*")
MAX_NGRAM = 4
STOP = {
    "a",
    "an",
    "the",
    "of",
    "to",
    "and",
    "or",
    "in",
    "on",
    "at",
    "is",
    "are",
    "was",
    "were",
    "be",
    "i",
    "you",
    "he",
    "she",
    "it",
    "we",
    "they",
    "that",
    "this",
    "for",
    "with",
    "as",
    "by",
}


def lemmas(db, w):
    """Candidate base forms for a token: itself, then whatever the forms table maps it to."""
    out = [w]
    for (lemma,) in db.execute(
        "SELECT DISTINCT e.word_lc FROM forms f JOIN entries e ON e.id=f.entry_id "
        "WHERE f.form_lc=? AND (f.tags IS NULL OR f.tags NOT LIKE 'form_of:%')",
        (w,),
    ):
        if lemma not in out:
            out.append(lemma)
    for (fo,) in db.execute(
        "SELECT DISTINCT s.form_of FROM senses s JOIN entries e ON e.id=s.entry_id "
        "WHERE e.word_lc=? AND s.form_of IS NOT NULL",
        (w,),
    ):
        if fo and fo.lower() not in out:
            out.append(fo.lower())
    return out


def uk_for(db, word_lc, limit=4):
    rows = db.execute(
        "SELECT e.pos, t.word FROM translations t JOIN entries e ON e.id=t.entry_id "
        "WHERE e.word_lc=? AND t.lang='uk' GROUP BY e.pos, t.word ORDER BY MIN(t.id) LIMIT ?",
        (word_lc, limit),
    ).fetchall()
    return rows


def gloss_for(db, word_lc):
    r = db.execute(
        "SELECT e.pos, s.gloss FROM senses s JOIN entries e ON e.id=s.entry_id "
        "WHERE e.word_lc=? AND s.form_of IS NULL ORDER BY e.id, s.idx LIMIT 1",
        (word_lc,),
    ).fetchone()
    return r


def has_entry(db, w):
    return db.execute("SELECT 1 FROM entries WHERE word_lc=? LIMIT 1", (w,)).fetchone() is not None


def is_real_word(db, w):
    """Has at least one sense that is not just 'form of X' / 'alternative of X'."""
    return (
        db.execute(
            "SELECT 1 FROM senses s JOIN entries e ON e.id=s.entry_id "
            "WHERE e.word_lc=? AND s.form_of IS NULL LIMIT 1",
            (w,),
        ).fetchone()
        is not None
    )


def resolve(db, w):
    """Follow 'form of' links until we reach a real headword ("gave up" -> "give up")."""
    seen = {w}
    while not is_real_word(db, w):
        r = db.execute(
            "SELECT s.form_of FROM senses s JOIN entries e ON e.id=s.entry_id "
            "WHERE e.word_lc=? AND s.form_of IS NOT NULL LIMIT 1",
            (w,),
        ).fetchone()
        if not r or r[0].lower() in seen:
            break
        w = r[0].lower()
        seen.add(w)
    return w


def analyze(db, sentence):
    toks = [t.lower().replace("’", "'") for t in TOKEN.findall(sentence)]
    lem = [lemmas(db, t) for t in toks]
    items, i = [], 0
    while i < len(toks):
        hit = None
        for n in range(min(MAX_NGRAM, len(toks) - i), 1, -1):  # longest multiword match first
            # lemma head first ("broke the ice" -> "break the ice", "turned out" -> "turn out"),
            # surface form last
            heads = lem[i][1:] + lem[i][:1]
            for head in heads:
                cand = " ".join([head] + toks[i + 1 : i + n])
                if has_entry(db, cand):
                    hit = (n, resolve(db, cand))
                    break
            if hit:
                break
        if hit:
            n, cand = hit
            items.append((" ".join(toks[i : i + n]), cand, True))
            i += n
            continue
        items.append((toks[i], pick_base(db, toks[i]), False))
        i += 1
    return items


def pick_base(db, w):
    """Priority: the word itself if translated → a genuine inflection's lemma if translated
    ("warned" → warn) → the word itself if it is a real headword ("the", not "thee")
    → whatever its 'form of' chain leads to."""
    if uk_for(db, w, 1):
        return w
    genuine = sorted(inflection_lemmas(db, w)) + [
        lemma
        for (lemma, tags) in db.execute(
            "SELECT DISTINCT e.word_lc, f.tags FROM forms f JOIN entries e ON e.id=f.entry_id "
            "WHERE f.form_lc=? AND f.tags IS NOT NULL AND f.tags NOT LIKE 'form_of:%'",
            (w,),
        )
        if any(k in tags for k in INFLECTION_TAGS)
    ]
    for cand in genuine:
        if uk_for(db, cand, 1):
            return cand
    if is_real_word(db, w):
        return w
    if genuine:
        return genuine[0]
    r = resolve(db, w)
    return r if has_entry(db, r) else None


def inflection_lemmas(db, w):
    """Lemmas reachable through genuine inflection tags (past, plural, -ing…), not abbreviations."""
    rows = db.execute(
        "SELECT DISTINCT s.form_of, s.tags FROM senses s JOIN entries e ON e.id=s.entry_id "
        "WHERE e.word_lc=? AND s.form_of IS NOT NULL",
        (w,),
    ).fetchall()
    return {fo.lower() for fo, tags in rows if fo and tags and any(k in tags for k in INFLECTION_TAGS)}


INFLECTION_TAGS = ("past", "plural", "participle", "present", "third-person", "comparative", "superlative", "gerund")


def show(db, sentence):
    print(f"\n» {sentence}")
    for surface, base, phrase in analyze(db, sentence):
        if base is None:
            print(f"  {surface:<18} —  (не знайдено)")
            continue
        uk = ", ".join(u for _, u in uk_for(db, base)) or "(лише англ. визначення)"
        mark = "★ " if phrase else "  "
        arrow = f" → {base}" if base != surface else ""
        g = gloss_for(db, base)
        print(f"{mark}{surface}{arrow}  [{g[0] if g else '?'}]  {uk}")
        if phrase and g:
            print(f"      ↳ {g[1][:90]}")


def stats(db, path):
    total = uk = en_only = missing = phrases = 0
    misses = []
    for line in open(path, encoding="utf-8"):
        line = line.strip()
        if not line:
            continue
        for surface, base, phrase in analyze(db, line):
            if not phrase and surface in STOP:
                continue
            total += 1
            phrases += phrase
            if base is None:
                missing += 1
                misses.append(surface)
            elif uk_for(db, base, 1):
                uk += 1
            else:
                en_only += 1

    def pct(x):
        return f"{100 * x / max(total, 1):.0f}%"

    print(f"lexemes (без службових): {total}")
    print(f"  з українським перекладом: {uk} ({pct(uk)})")
    print(f"  лише англ. визначення:    {en_only} ({pct(en_only)})")
    print(f"  не знайдено:              {missing} ({pct(missing)})  {sorted(set(misses))[:25]}")
    print(f"  ідіом/фраз знайдено:      {phrases}")


if __name__ == "__main__":
    db = sqlite3.connect(sys.argv[1])
    if sys.argv[2] == "--stats":
        stats(db, sys.argv[3])
    else:
        for s in sys.argv[2:]:
            show(db, s)

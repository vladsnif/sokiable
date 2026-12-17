"""End-to-end test: tiny kaikki-format JSONL -> build_dict.py -> SQLite."""

import gzip
import json
import sqlite3
import subprocess
import sys
from pathlib import Path

import pytest

SCRIPT = Path(__file__).resolve().parent.parent / "build_dict.py"

ENTRIES = [
    # plain word with a top-level translation and a sense-level one
    {
        "word": "dog",
        "lang_code": "en",
        "pos": "noun",
        "sounds": [{"ipa": "/dɔɡ/", "tags": ["US"]}],
        "senses": [
            {
                "glosses": ["A domesticated canine."],
                "examples": [{"text": "The dog barked."}],
                "translations": [{"lang_code": "uk", "word": "пес", "sense": "animal"}],
            }
        ],
        "translations": [{"lang_code": "uk", "word": "собака"}, {"lang_code": "de", "word": "Hund"}],
    },
    # several senses, one filtered out by an "obsolete" tag, plus inflected forms
    {
        "word": "run",
        "lang_code": "en",
        "pos": "verb",
        "senses": [
            {"glosses": ["To move quickly."]},
            {"glosses": ["To operate."]},
            {"glosses": ["Ancient meaning."], "tags": ["obsolete"]},
        ],
        "forms": [{"form": "ran", "tags": ["past"]}, {"form": "runs", "tags": ["present", "third-person"]}],
    },
    # no translations at all, but has a gloss: kept as an English-only entry
    {"word": "serendipity", "lang_code": "en", "pos": "noun", "senses": [{"glosses": ["A happy accident."]}]},
    # nothing to keep: no glosses and no translations
    {"word": "empty", "lang_code": "en", "pos": "adj", "senses": [{"tags": ["rare"]}]},
    # quote and apostrophe in the headword, and a phrase
    {
        "word": "rock 'n' \"roll\"; DROP TABLE entries;--",
        "lang_code": "en",
        "pos": "phrase",
        "senses": [{"glosses": ["A music genre."]}],
        "translations": [{"lang_code": "uk", "word": "рок-н-рол"}],
    },
    # skipped part of speech and non-English entry
    {"word": "Paris", "lang_code": "en", "pos": "name", "senses": [{"glosses": ["A city."]}]},
    {"word": "chien", "lang_code": "fr", "pos": "noun", "senses": [{"glosses": ["dog"]}]},
    # inflected-form entry: form_of link
    {
        "word": "went",
        "lang_code": "en",
        "pos": "verb",
        "senses": [{"glosses": ["simple past of go"], "tags": ["past"], "form_of": [{"word": "go"}]}],
    },
]

# Lines that are not usable entries; none of them may stop the import.
BAD_LINES = [
    '{"word": "broken", "lang_code": "en", "senses": [',  # truncated JSON
    "not json at all",
    "",
    "[]",  # valid JSON, not an object
    "null",
    '{"lang_code": "en", "pos": "noun"}',  # no headword
    '{"word": 42, "lang_code": "en"}',  # headword of the wrong type
]


@pytest.fixture
def built(tmp_path):
    lines = [json.dumps(e, ensure_ascii=False) for e in ENTRIES]
    # Put a bad line before, between and after the good ones.
    lines = BAD_LINES[:3] + lines[:3] + BAD_LINES[3:] + lines[3:] + BAD_LINES[:2]
    src = tmp_path / "en.jsonl.gz"
    with gzip.open(src, "wt", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    dst = tmp_path / "dict.sqlite"
    subprocess.run([sys.executable, "-I", str(SCRIPT), str(src), str(dst), "--langs", "uk,de"], check=True)  # noqa: S603
    db = sqlite3.connect(dst)
    yield db
    db.close()


def test_entries(built):
    words = {r[0] for r in built.execute("SELECT word FROM entries")}
    assert words == {"dog", "run", "serendipity", "rock 'n' \"roll\"; DROP TABLE entries;--", "went"}


def test_entry_fields(built):
    row = built.execute("SELECT word_lc, pos, ipa, is_phrase FROM entries WHERE word='dog'").fetchone()
    assert row == ("dog", "noun", "/dɔɡ/", 0)
    assert built.execute("SELECT is_phrase FROM entries WHERE pos='phrase'").fetchone() == (1,)


def test_quotes_stored_verbatim(built):
    # The hostile headword must be stored as data and the tables must still exist.
    assert built.execute("SELECT count(*) FROM entries WHERE word LIKE '%DROP TABLE%'").fetchone() == (1,)
    assert built.execute("SELECT count(*) FROM senses").fetchone()[0] > 0


def test_senses_filter_obsolete(built):
    glosses = [
        r[0] for r in built.execute("SELECT gloss FROM senses s JOIN entries e ON e.id=s.entry_id WHERE word='run'")
    ]
    assert glosses == ["To move quickly.", "To operate."]


def test_example_and_form_of(built):
    assert built.execute("SELECT example FROM senses WHERE gloss='A domesticated canine.'").fetchone() == (
        "The dog barked.",
    )
    assert built.execute("SELECT form_of FROM senses WHERE gloss='simple past of go'").fetchone() == ("go",)


def test_translations(built):
    rows = built.execute(
        "SELECT lang, t.word, sense_id IS NULL FROM translations t JOIN entries e ON e.id=t.entry_id "
        "WHERE e.word='dog' ORDER BY lang, t.word"
    ).fetchall()
    assert rows == [("de", "Hund", 1), ("uk", "пес", 0), ("uk", "собака", 1)]


def test_language_filter(built):
    assert {r[0] for r in built.execute("SELECT DISTINCT lang FROM translations")} == {"de", "uk"}


def test_forms(built):
    assert built.execute(
        "SELECT form_lc FROM forms f JOIN entries e ON e.id=f.entry_id WHERE e.word='run' ORDER BY 1"
    ).fetchall() == [
        ("ran",),
        ("runs",),
    ]


def test_meta(built):
    meta = dict(built.execute("SELECT key, value FROM meta"))
    assert meta["schema"] == "2"
    assert meta["langs"] == "de,uk"

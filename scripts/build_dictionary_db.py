#!/usr/bin/env python3
"""Builds the offline bundled SQLite dictionary database for Lexa.

Usage examples:
  # Build immediately from curated seed data only:
  python3 scripts/build_dictionary_db.py \
      --seed Sources/LexaCore/Resources/dictionary.json \
      --out Sources/LexaCore/Resources/lexa.sqlite

  # Build a full offline database from ECDICT + Kaikki (Wiktionary JSONL):
  python3 scripts/build_dictionary_db.py \
      --seed Sources/LexaCore/Resources/dictionary.json \
      --ecdict /path/to/ecdict.csv \
      --kaikki /path/to/kaikki.org-dictionary-English.jsonl.gz \
      --top 50000 \
      --out Sources/LexaCore/Resources/lexa.sqlite
"""

from __future__ import annotations

import argparse
import csv
import datetime as dt
import gzip
import json
import re
import sqlite3
import sys
from pathlib import Path
from typing import Any, Iterator

SCHEMA_SQL = """
PRAGMA journal_mode = OFF;
PRAGMA synchronous = OFF;
PRAGMA foreign_keys = ON;

CREATE TABLE meta (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);

CREATE TABLE entries (
    word TEXT PRIMARY KEY,
    word_len INTEGER NOT NULL,
    phonetic_us TEXT NOT NULL DEFAULT '',
    source TEXT NOT NULL DEFAULT 'bundled',
    freq_rank INTEGER,
    pos_chinese_json TEXT NOT NULL DEFAULT '{}'
);

CREATE TABLE senses (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    word TEXT NOT NULL REFERENCES entries(word) ON DELETE CASCADE,
    pos TEXT NOT NULL,
    sense_order INTEGER NOT NULL,
    english_definition TEXT NOT NULL,
    example_sentence TEXT NOT NULL DEFAULT '',
    chinese_meaning TEXT NOT NULL DEFAULT ''
);

CREATE TABLE derivatives (
    word TEXT NOT NULL REFERENCES entries(word) ON DELETE CASCADE,
    derived_word TEXT NOT NULL,
    part_of_speech TEXT NOT NULL DEFAULT '',
    PRIMARY KEY (word, derived_word, part_of_speech)
);

CREATE TABLE relations (
    word TEXT NOT NULL REFERENCES entries(word) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK (kind IN ('synonym', 'antonym')),
    target_word TEXT NOT NULL,
    PRIMARY KEY (word, kind, target_word)
);

CREATE TABLE phrases (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    word TEXT NOT NULL REFERENCES entries(word) ON DELETE CASCADE,
    text TEXT NOT NULL,
    english_meaning TEXT NOT NULL DEFAULT '',
    example_sentence TEXT NOT NULL DEFAULT '',
    chinese_meaning TEXT NOT NULL DEFAULT ''
);

CREATE TABLE lemmas (
    inflected TEXT PRIMARY KEY,
    base_word TEXT NOT NULL
);

CREATE TABLE phrase_index (
    phrase_text TEXT NOT NULL,
    word TEXT NOT NULL REFERENCES entries(word) ON DELETE CASCADE,
    PRIMARY KEY (phrase_text, word)
);

CREATE INDEX idx_entries_len ON entries(word_len);
CREATE INDEX idx_entries_freq ON entries(freq_rank);
CREATE INDEX idx_senses_word ON senses(word, sense_order);
CREATE INDEX idx_derivatives_word ON derivatives(word);
CREATE INDEX idx_relations_word ON relations(word, kind);
CREATE INDEX idx_phrases_word ON phrases(word);
CREATE INDEX idx_phrase_index_text ON phrase_index(phrase_text);
"""

POS_MAP = {
    "n": "noun",
    "n.": "noun",
    "noun": "noun",
    "v": "verb",
    "v.": "verb",
    "vt": "verb",
    "vt.": "verb",
    "vi": "verb",
    "vi.": "verb",
    "verb": "verb",
    "a": "adjective",
    "a.": "adjective",
    "adj": "adjective",
    "adj.": "adjective",
    "adjective": "adjective",
    "ad": "adverb",
    "ad.": "adverb",
    "adv": "adverb",
    "adv.": "adverb",
    "adverb": "adverb",
    "prep": "preposition",
    "prep.": "preposition",
    "conj": "conjunction",
    "conj.": "conjunction",
    "pron": "pronoun",
    "pron.": "pronoun",
    "int": "interjection",
    "int.": "interjection",
    "interj": "interjection",
    "interj.": "interjection",
    "num": "numeral",
    "num.": "numeral",
    "art": "article",
    "art.": "article",
    "phrase": "phrase",
}

ASCII_WORD_RE = re.compile(r"^[a-zA-Z][a-zA-Z '\-]*$")
ECDICT_POS_LINE_RE = re.compile(r"^([a-z]{1,6}\.)\s*(.+)$", re.IGNORECASE)


def normalize_word(raw: str) -> str:
    return re.sub(r"\s+", " ", raw.strip()).lower()


def is_valid_english_word(word: str) -> bool:
    return bool(word) and len(word) <= 64 and bool(ASCII_WORD_RE.match(word))


def parse_ecdict_pos_chinese(translation: str) -> dict[str, str]:
    """Splits ECDICT multiline translation text into a POS -> Chinese gloss map."""
    if not translation:
        return {}
    buckets: dict[str, list[str]] = {}
    for line in translation.replace("\\n", "\n").splitlines():
        line = line.strip()
        if not line or line.startswith("["):
            continue
        match = ECDICT_POS_LINE_RE.match(line)
        if match:
            raw_pos = match.group(1).lower()
            pos = POS_MAP.get(raw_pos, raw_pos.rstrip("."))
            gloss = match.group(2).strip()
        else:
            pos = "general"
            gloss = line
        if gloss:
            buckets.setdefault(pos, []).append(gloss)
    return {pos: "；".join(items) for pos, items in buckets.items()}


def parse_ecdict_exchange(word: str, exchange: str) -> list[tuple[str, str]]:
    """Extracts (inflected, base_word) pairs from ECDICT exchange field."""
    if not exchange:
        return []
    pairs: list[tuple[str, str]] = []
    lemma_base: str | None = None
    forms: list[str] = []
    for part in exchange.split("/"):
        if ":" not in part:
            continue
        code, value = part.split(":", 1)
        value = normalize_word(value)
        if not is_valid_english_word(value):
            continue
        if code == "0":
            lemma_base = value
        elif code in {"p", "d", "i", "3", "s", "r", "t"}:
            forms.append(value)
    if lemma_base and lemma_base != word:
        pairs.append((word, lemma_base))
    for form in forms:
        if form != word:
            pairs.append((form, word))
    return pairs


def open_text_auto(path: Path) -> Iterator[str]:
    if path.suffix == ".gz":
        with gzip.open(path, "rt", encoding="utf-8", errors="ignore") as f:
            yield from f
    else:
        with path.open("r", encoding="utf-8", errors="ignore") as f:
            yield from f


def format_ipa(raw: str) -> str:
    ipa = raw.strip()
    if not ipa:
        return ""
    if ipa.startswith("/") and ipa.endswith("/"):
        return ipa
    if ipa.startswith("[") and ipa.endswith("]"):
        return f"/{ipa[1:-1]}/"
    return f"/{ipa}/"


def ingest_seed(conn: sqlite3.Connection, seed_path: Path) -> set[str]:
    entries = json.loads(seed_path.read_text(encoding="utf-8"))
    seeded_words: set[str] = set()

    for entry in entries:
        word = normalize_word(entry["word"])
        if not word:
            continue
        seeded_words.add(word)
        phonetic = entry.get("phoneticUS", "")
        conn.execute(
            """
            INSERT OR REPLACE INTO entries (word, word_len, phonetic_us, source, freq_rank, pos_chinese_json)
            VALUES (?, ?, ?, 'bundled', NULL, '{}')
            """,
            (word, len(word), phonetic),
        )
        for idx, sense in enumerate(entry.get("senses", [])):
            conn.execute(
                """
                INSERT INTO senses (word, pos, sense_order, english_definition, example_sentence, chinese_meaning)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (
                    word,
                    sense.get("partOfSpeech", "definition").lower(),
                    idx,
                    sense.get("englishDefinition", ""),
                    sense.get("exampleSentence", ""),
                    sense.get("chineseMeaning", ""),
                ),
            )
        for deriv in entry.get("derivatives", []):
            d_word = normalize_word(deriv.get("word", ""))
            if d_word:
                conn.execute(
                    """
                    INSERT OR IGNORE INTO derivatives (word, derived_word, part_of_speech)
                    VALUES (?, ?, ?)
                    """,
                    (word, d_word, deriv.get("partOfSpeech", "")),
                )
        for syn in entry.get("synonyms", []):
            syn_word = normalize_word(syn)
            if syn_word:
                conn.execute(
                    "INSERT OR IGNORE INTO relations (word, kind, target_word) VALUES (?, 'synonym', ?)",
                    (word, syn_word),
                )
        for ant in entry.get("antonyms", []):
            ant_word = normalize_word(ant)
            if ant_word:
                conn.execute(
                    "INSERT OR IGNORE INTO relations (word, kind, target_word) VALUES (?, 'antonym', ?)",
                    (word, ant_word),
                )
        for phrase in entry.get("phrases", []):
            text = phrase.get("text", "").strip()
            if not text:
                continue
            conn.execute(
                """
                INSERT INTO phrases (word, text, english_meaning, example_sentence, chinese_meaning)
                VALUES (?, ?, ?, ?, ?)
                """,
                (
                    word,
                    text,
                    phrase.get("englishMeaning", ""),
                    phrase.get("exampleSentence", ""),
                    phrase.get("chineseMeaning", ""),
                ),
            )
            conn.execute(
                "INSERT OR IGNORE INTO phrase_index (phrase_text, word) VALUES (?, ?)",
                (normalize_word(text), word),
            )

    return seeded_words


def ingest_ecdict(
    conn: sqlite3.Connection,
    ecdict_path: Path,
    seeded_words: set[str],
    top_n: int | None,
) -> int:
    rows_read = 0
    rows_kept = 0
    candidates: list[dict[str, str]] = []

    with ecdict_path.open("r", encoding="utf-8", errors="ignore", newline="") as f:
        reader = csv.DictReader(f)
        for row in reader:
            rows_read += 1
            word = normalize_word(row.get("word") or "")
            if not is_valid_english_word(word):
                continue
            bnc_raw = (row.get("bnc") or "").strip()
            frq_raw = (row.get("frq") or "").strip()
            bnc = int(bnc_raw) if bnc_raw.isdigit() and int(bnc_raw) > 0 else 999_999
            frq = int(frq_raw) if frq_raw.isdigit() and int(frq_raw) > 0 else 999_999
            rank = min(bnc, frq)
            row["_word"] = word
            row["_rank"] = str(rank if rank < 999_999 else 999_999)
            candidates.append(row)

    if top_n is not None and top_n > 0:
        candidates.sort(key=lambda r: (int(r["_rank"]), len(r["_word"]), r["_word"]))
        selected = []
        seen = set()
        for r in candidates:
            w = r["_word"]
            if w in seeded_words or len(selected) < top_n:
                if w not in seen:
                    seen.add(w)
                    selected.append(r)
        candidates = selected

    for row in candidates:
        word = row["_word"]
        rank_int = int(row["_rank"])
        freq_rank = rank_int if rank_int < 999_999 else None
        phonetic = format_ipa(row.get("phonetic") or "")
        pos_chinese = parse_ecdict_pos_chinese(row.get("translation") or "")
        pos_chinese_json = json.dumps(pos_chinese, ensure_ascii=False)
        definition_raw = (row.get("definition") or "").replace("\\n", "\n").strip()

        for inflected, base in parse_ecdict_exchange(word, row.get("exchange") or ""):
            conn.execute(
                "INSERT OR IGNORE INTO lemmas (inflected, base_word) VALUES (?, ?)",
                (inflected, base),
            )

        if word in seeded_words:
            # Preserve curated seed senses; only fill missing phonetic/freq/pos_chinese.
            conn.execute(
                """
                UPDATE entries
                SET freq_rank = COALESCE(freq_rank, ?),
                    phonetic_us = CASE WHEN phonetic_us = '' THEN ? ELSE phonetic_us END,
                    pos_chinese_json = CASE WHEN pos_chinese_json = '{}' THEN ? ELSE pos_chinese_json END
                WHERE word = ?
                """,
                (freq_rank, phonetic, pos_chinese_json, word),
            )
            continue

        conn.execute(
            """
            INSERT OR IGNORE INTO entries (word, word_len, phonetic_us, source, freq_rank, pos_chinese_json)
            VALUES (?, ?, ?, 'ecdict', ?, ?)
            """,
            (word, len(word), phonetic, freq_rank, pos_chinese_json),
        )

        # Add ECDICT English definitions as baseline senses (Kaikki overwrites them when provided).
        if definition_raw:
            for idx, line in enumerate(definition_raw.splitlines()[:6]):
                line = line.strip()
                if not line:
                    continue
                match = ECDICT_POS_LINE_RE.match(line)
                if match:
                    pos = POS_MAP.get(match.group(1).lower(), match.group(1).lower().rstrip("."))
                    eng_def = match.group(2).strip()
                else:
                    pos = "definition"
                    eng_def = line
                if eng_def:
                    conn.execute(
                        """
                        INSERT INTO senses (word, pos, sense_order, english_definition, example_sentence, chinese_meaning)
                        VALUES (?, ?, ?, ?, '', '')
                        """,
                        (word, pos, idx, eng_def),
                    )
        rows_kept += 1

    print(f"ECDICT: scanned {rows_read} rows, added {rows_kept} entries")
    return rows_kept


def pick_us_ipa(sounds: list[dict[str, Any]]) -> str:
    fallback = ""
    for sound in sounds:
        ipa = sound.get("ipa")
        if not ipa:
            continue
        tags = {t.lower() for t in (sound.get("tags") or [])}
        if any(tag in tags for tag in ("us", "general-american", "ga", "american")):
            return format_ipa(ipa)
        if not fallback:
            fallback = format_ipa(ipa)
    return fallback


def ingest_kaikki(
    conn: sqlite3.Connection,
    kaikki_path: Path,
    seeded_words: set[str],
    allowed_words: set[str] | None,
) -> int:
    """Enriches entries with structured Wiktionary senses, examples, US IPA, relations, and phrases."""
    updated_words: set[str] = set()
    cleared_ecdict_senses: set[str] = set()
    sense_counters: dict[str, int] = {}

    for raw_line in open_text_auto(kaikki_path):
        raw_line = raw_line.strip()
        if not raw_line:
            continue
        try:
            obj = json.loads(raw_line)
        except json.JSONDecodeError:
            continue

        if obj.get("lang_code") != "en":
            continue
        word = normalize_word(obj.get("word") or "")
        if not is_valid_english_word(word) or word in seeded_words:
            continue
        if allowed_words is not None and word not in allowed_words:
            continue

        pos_raw = (obj.get("pos") or "definition").lower()
        pos = POS_MAP.get(pos_raw, pos_raw)
        us_ipa = pick_us_ipa(obj.get("sounds") or [])

        conn.execute(
            """
            INSERT OR IGNORE INTO entries (word, word_len, phonetic_us, source, freq_rank, pos_chinese_json)
            VALUES (?, ?, ?, 'kaikki', NULL, '{}')
            """,
            (word, len(word), us_ipa),
        )
        if us_ipa:
            conn.execute(
                "UPDATE entries SET phonetic_us = ? WHERE word = ? AND (source != 'bundled')",
                (us_ipa, word),
            )
        conn.execute(
            "UPDATE entries SET source = 'kaikki' WHERE word = ? AND source = 'ecdict'",
            (word,),
        )

        # Replace plain ECDICT English senses once we have structured Kaikki senses.
        senses = obj.get("senses") or []
        if senses and word not in cleared_ecdict_senses:
            conn.execute("DELETE FROM senses WHERE word = ?", (word,))
            cleared_ecdict_senses.add(word)

        for sense in senses[:5]:
            glosses = sense.get("glosses") or sense.get("raw_glosses") or []
            if not glosses:
                continue
            eng_def = " ".join(glosses).strip()
            if not eng_def or eng_def.startswith("Alternative spelling of"):
                continue
            examples = sense.get("examples") or []
            example_text = ""
            for ex in examples:
                text = (ex.get("text") or "").strip()
                if text:
                    example_text = text
                    break
            order = sense_counters.get(word, 0)
            sense_counters[word] = order + 1
            conn.execute(
                """
                INSERT INTO senses (word, pos, sense_order, english_definition, example_sentence, chinese_meaning)
                VALUES (?, ?, ?, ?, ?, '')
                """,
                (word, pos, order, eng_def, example_text),
            )

        for deriv in (obj.get("derived") or [])[:12]:
            d_word = normalize_word(deriv.get("word") or "")
            if d_word and d_word != word and is_valid_english_word(d_word):
                conn.execute(
                    "INSERT OR IGNORE INTO derivatives (word, derived_word, part_of_speech) VALUES (?, ?, '')",
                    (word, d_word),
                )

        for syn in (obj.get("synonyms") or [])[:10]:
            s_word = normalize_word(syn.get("word") or "")
            if s_word and s_word != word:
                conn.execute(
                    "INSERT OR IGNORE INTO relations (word, kind, target_word) VALUES (?, 'synonym', ?)",
                    (word, s_word),
                )

        for ant in (obj.get("antonyms") or [])[:10]:
            a_word = normalize_word(ant.get("word") or "")
            if a_word and a_word != word:
                conn.execute(
                    "INSERT OR IGNORE INTO relations (word, kind, target_word) VALUES (?, 'antonym', ?)",
                    (word, a_word),
                )

        if pos_raw in {"phrase", "idiom", "proverb"} and " " in word:
            conn.execute(
                "INSERT OR IGNORE INTO phrase_index (phrase_text, word) VALUES (?, ?)",
                (word, word),
            )

        updated_words.add(word)

    print(f"Kaikki: enriched {len(updated_words)} entries")
    return len(updated_words)


def main() -> None:
    parser = argparse.ArgumentParser(description="Build offline Lexa SQLite dictionary database.")
    parser.add_argument("--seed", type=Path, default=None, help="Curated seed JSON path")
    parser.add_argument("--ecdict", type=Path, default=None, help="ECDICT CSV path")
    parser.add_argument("--kaikki", type=Path, default=None, help="Kaikki Wiktionary JSONL(.gz) path")
    parser.add_argument("--top", type=int, default=50000, help="Keep top N words by ECDICT frequency rank (0 = all)")
    parser.add_argument("--out", type=Path, required=True, help="Output SQLite file path")
    args = parser.parse_args()

    if not any([args.seed, args.ecdict, args.kaikki]):
        parser.error("Provide at least one of --seed, --ecdict, or --kaikki.")

    args.out.parent.mkdir(parents=True, exist_ok=True)
    if args.out.exists():
        args.out.unlink()

    conn = sqlite3.connect(str(args.out))
    try:
        conn.executescript(SCHEMA_SQL)
        seeded_words: set[str] = set()
        sources: list[str] = []

        if args.seed:
            seeded_words = ingest_seed(conn, args.seed)
            sources.append(f"seed:{args.seed.name}")
            print(f"Seed: inserted {len(seeded_words)} curated entries")

        if args.ecdict:
            top_n = None if args.top == 0 else args.top
            ingest_ecdict(conn, args.ecdict, seeded_words, top_n=top_n)
            sources.append("ECDICT (MIT)")

        if args.kaikki:
            allowed_words: set[str] | None = None
            if args.ecdict and args.top > 0:
                allowed_words = {row[0] for row in conn.execute("SELECT word FROM entries")}
            ingest_kaikki(conn, args.kaikki, seeded_words, allowed_words=allowed_words)
            sources.append("Kaikki/Wiktionary (CC BY-SA)")

        total_entries = conn.execute("SELECT COUNT(*) FROM entries").fetchone()[0]
        total_lemmas = conn.execute("SELECT COUNT(*) FROM lemmas").fetchone()[0]
        conn.executemany(
            "INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)",
            [
                ("schema_version", "1"),
                ("built_at", dt.datetime.now(dt.timezone.utc).isoformat()),
                ("sources", ", ".join(sources)),
                ("entry_count", str(total_entries)),
                ("lemma_count", str(total_lemmas)),
            ],
        )
        conn.commit()
        conn.execute("VACUUM")
        print(f"Done: {total_entries} entries, {total_lemmas} lemma mappings -> {args.out}")
    finally:
        conn.close()


if __name__ == "__main__":
    main()

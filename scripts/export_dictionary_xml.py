#!/usr/bin/env python3
"""Exports Lexa dictionary entries to Apple Dictionary Services XML.

Reads from Sources/LexaCore/Resources/lexa.sqlite by default (falling back to
Sources/LexaCore/Resources/dictionary.json if no SQLite database is present).

Build the resulting bundle into ~/Library/Dictionaries/Lexa.dictionary using
Apple's Dictionary Development Kit (from Additional Tools for Xcode):
  python3 scripts/export_dictionary_xml.py --limit 100000
  <DDK>/bin/build_dict.sh "Lexa" dist/dictionary/LexaDictionary.xml \
      dist/dictionary/LexaDictionary.css dist/dictionary/LexaInfo.plist
"""

from __future__ import annotations

import argparse
import html
import json
import re
import sqlite3
from collections import defaultdict
from pathlib import Path
from typing import Any, Iterator, TextIO
from urllib.parse import quote

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_DB = ROOT / "Sources" / "LexaCore" / "Resources" / "lexa.sqlite"
DEFAULT_JSON = ROOT / "Sources" / "LexaCore" / "Resources" / "dictionary.json"
DEFAULT_OUT_DIR = ROOT / "dist" / "dictionary"

INVALID_XML_RE = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]")

CSS_CONTENT = """@charset "UTF-8";
body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; line-height: 1.4; color: #1d1d1f; }
h1 { font-size: 145%; font-weight: 700; margin: 0 0 0.2em 0; }
.pr { color: #6e6e73; font-family: ui-monospace, SFMono-Regular, monospace; font-size: 92%; display: block; margin-bottom: 0.55em; }
.pos-group { margin-bottom: 0.65em; }
.pos-header { margin-bottom: 0.15em; }
.pos { color: #0a66c2; font-weight: 600; font-size: 82%; text-transform: uppercase; letter-spacing: 0.03em; }
.pos-zh { color: #3a3a3c; font-size: 92%; margin-left: 0.35em; }
.sense { margin: 0.18em 0 0.25em 0.6em; }
.def { display: inline; }
.zh { color: #48484a; font-size: 91%; margin-top: 0.05em; }
.ex { color: #6e6e73; font-style: italic; font-size: 90%; margin-top: 0.05em; }
.rel, .phrases { margin-top: 0.45em; font-size: 90%; }
.ph { font-weight: 600; }
.footer { margin-top: 0.7em; padding-top: 0.35em; border-top: 1px solid #e5e5ea; font-size: 86%; }
.footer a { color: #0a66c2; text-decoration: none; }
@media (prefers-color-scheme: dark) {
  body { color: #f5f5f7; }
  .pr, .ex { color: #a1a1a6; }
  .pos { color: #64a6ff; }
  .pos-zh, .zh { color: #d1d1d6; }
  .footer { border-top-color: #3a3a3c; }
  .footer a { color: #64a6ff; }
}
"""

INFO_PLIST = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleIdentifier</key><string>com.lexa.dictionary.system</string>
  <key>CFBundleName</key><string>Lexa</string>
  <key>CFBundleDisplayName</key><string>Lexa</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>DCSDictionaryManufacturerName</key><string>Lexa</string>
  <key>DCSDictionaryFrontMatterReferenceID</key><string>front_back_matter</string>
  <key>DCSDictionaryUseSystemAppearance</key><true/>
</dict>
</plist>
"""


def esc(text: str) -> str:
    cleaned = INVALID_XML_RE.sub("", text)
    return html.escape(cleaned, quote=True)


def clean_ipa(ipa: str) -> str:
    text = ipa.strip()
    if text.startswith("//") and text.endswith("//"):
        text = "/" + text.strip("/") + "/"
    return text


def write_xml_header(out: TextIO) -> None:
    out.write('<?xml version="1.0" encoding="UTF-8"?>\n')
    out.write(
        '<d:dictionary xmlns="http://www.w3.org/1999/xhtml" '
        'xmlns:d="http://www.apple.com/DTDs/DictionaryService-1.0.rng">\n'
    )
    out.write(
        '  <d:entry id="front_back_matter" d:title="Lexa Dictionary">\n'
        '    <h1>Lexa English–Chinese Dictionary</h1>\n'
        '    <p>Offline dictionary built from Lexa curated entries, ECDICT (MIT), and Kaikki/Wiktionary (CC BY-SA).</p>\n'
        '  </d:entry>\n'
    )


def write_entry(
    out: TextIO,
    entry_index: int,
    word: str,
    phonetic: str,
    pos_chinese: dict[str, str],
    senses: list[tuple[str, str, str, str]],
    derivatives: list[str],
    synonyms: list[str],
    antonyms: list[str],
    phrases: list[tuple[str, str, str]],
    lemmas: list[str],
) -> None:
    word_id = f"lexa_{entry_index}"
    out.write(f'  <d:entry id="{word_id}" d:title="{esc(word)}">\n')

    seen_keys: set[str] = set()
    for key in [word, *lemmas]:
        norm = key.strip().lower()
        if norm and norm not in seen_keys:
            seen_keys.add(norm)
            out.write(f'    <d:index d:value="{esc(key)}"/>\n')

    out.write(f"    <h1>{esc(word)}</h1>\n")
    ipa = clean_ipa(phonetic)
    if ipa:
        out.write(f'    <span class="pr">US {esc(ipa)}</span>\n')

    # Group senses by POS while preserving order
    grouped: dict[str, list[tuple[str, str, str]]] = {}
    for pos, eng_def, ex, zh in senses:
        grouped.setdefault(pos, []).append((eng_def, ex, zh))

    for pos, items in grouped.items():
        pos_zh = pos_chinese.get(pos, "")
        out.write('    <div class="pos-group">\n')
        out.write('      <div class="pos-header">')
        out.write(f'<span class="pos">{esc(pos)}</span>')
        if pos_zh:
            out.write(f'<span class="pos-zh">{esc(pos_zh)}</span>')
        out.write("</div>\n")
        for eng_def, ex, zh in items:
            out.write('      <div class="sense">')
            out.write(f'<span class="def">{esc(eng_def)}</span>')
            if zh:
                out.write(f'<div class="zh">{esc(zh)}</div>')
            if ex:
                out.write(f'<div class="ex">{esc(ex)}</div>')
            out.write("</div>\n")
        out.write("    </div>\n")

    # If an ECDICT entry had Chinese glosses with no English senses, show them.
    if not grouped and pos_chinese:
        for pos, gloss in pos_chinese.items():
            out.write('    <div class="pos-group">\n')
            out.write(
                f'      <div class="pos-header"><span class="pos">{esc(pos)}</span>'
                f'<span class="pos-zh">{esc(gloss)}</span></div>\n'
            )
            out.write("    </div>\n")

    if derivatives:
        out.write(f'    <div class="rel"><b>Derivatives:</b> {esc(", ".join(derivatives[:12]))}</div>\n')
    if synonyms:
        out.write(f'    <div class="rel"><b>Synonyms:</b> {esc(", ".join(synonyms[:10]))}</div>\n')
    if antonyms:
        out.write(f'    <div class="rel"><b>Antonyms:</b> {esc(", ".join(antonyms[:10]))}</div>\n')

    if phrases:
        out.write('    <div class="phrases"><b>Phrases</b>\n')
        for text, eng_meaning, zh_meaning in phrases[:8]:
            zh_part = f' <span class="zh">({esc(zh_meaning)})</span>' if zh_meaning else ""
            out.write(
                f'      <div><span class="ph">{esc(text)}</span>: '
                f"{esc(eng_meaning)}{zh_part}</div>\n"
            )
        out.write("    </div>\n")

    encoded = quote(word, safe="")
    out.write(f'    <div class="footer"><a href="lexa://lookup?word={encoded}">Open in Lexa</a></div>\n')
    out.write("  </d:entry>\n")


class SortedGroupCursor:
    """Streams (word, row_tuple) sorted by word and yields grouped lists on demand."""

    def __init__(self, conn: sqlite3.Connection, sql: str) -> None:
        self._iter: Iterator[tuple[Any, ...]] = iter(conn.execute(sql))
        self._pending: tuple[Any, ...] | None = next(self._iter, None)

    def pop_for(self, word: str) -> list[tuple[Any, ...]]:
        while self._pending is not None and self._pending[0] < word:
            self._pending = next(self._iter, None)
        if self._pending is None or self._pending[0] != word:
            return []
        rows: list[tuple[Any, ...]] = []
        while self._pending is not None and self._pending[0] == word:
            rows.append(self._pending[1:])
            self._pending = next(self._iter, None)
        return rows


def export_from_sqlite(db_path: Path, out_xml: Path, limit: int) -> int:
    conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
    try:
        # Build lemma index: base_word -> [inflected, ...]
        lemmas_by_base: dict[str, list[str]] = defaultdict(list)
        for inflected, base_word in conn.execute("SELECT inflected, base_word FROM lemmas"):
            lemmas_by_base[base_word].append(inflected)

        selected_words: set[str] | None = None
        if limit > 0:
            rows = conn.execute(
                """
                SELECT word FROM entries
                ORDER BY CASE WHEN source = 'bundled' THEN 0 ELSE 1 END,
                         COALESCE(freq_rank, 999999) ASC,
                         word ASC
                LIMIT ?
                """,
                (limit,),
            ).fetchall()
            selected_words = {r[0] for r in rows}

        entries_cur = conn.execute(
            "SELECT word, phonetic_us, pos_chinese_json FROM entries ORDER BY word ASC"
        )
        senses_cur = SortedGroupCursor(
            conn,
            "SELECT word, pos, english_definition, example_sentence, chinese_meaning "
            "FROM senses ORDER BY word ASC, sense_order ASC",
        )
        derivs_cur = SortedGroupCursor(
            conn,
            "SELECT word, derived_word FROM derivatives ORDER BY word ASC, derived_word ASC",
        )
        rels_cur = SortedGroupCursor(
            conn,
            "SELECT word, kind, target_word FROM relations ORDER BY word ASC, kind ASC, target_word ASC",
        )
        phrases_cur = SortedGroupCursor(
            conn,
            "SELECT word, text, english_meaning, chinese_meaning FROM phrases ORDER BY word ASC, id ASC",
        )

        count = 0
        with out_xml.open("w", encoding="utf-8") as out:
            write_xml_header(out)
            for word, phonetic, pos_chinese_json in entries_cur:
                if selected_words is not None and word not in selected_words:
                    continue
                pos_chinese: dict[str, str] = {}
                if pos_chinese_json and pos_chinese_json != "{}":
                    try:
                        pos_chinese = json.loads(pos_chinese_json)
                    except json.JSONDecodeError:
                        pos_chinese = {}

                senses = senses_cur.pop_for(word)
                derivatives = [r[0] for r in derivs_cur.pop_for(word)]
                rels = rels_cur.pop_for(word)
                synonyms = [target for kind, target in rels if kind == "synonym"]
                antonyms = [target for kind, target in rels if kind == "antonym"]
                phrases = phrases_cur.pop_for(word)
                lemmas = lemmas_by_base.get(word, [])

                write_entry(
                    out=out,
                    entry_index=count,
                    word=word,
                    phonetic=phonetic or "",
                    pos_chinese=pos_chinese,
                    senses=senses,
                    derivatives=derivatives,
                    synonyms=synonyms,
                    antonyms=antonyms,
                    phrases=phrases,
                    lemmas=lemmas,
                )
                count += 1
            out.write("</d:dictionary>\n")
        return count
    finally:
        conn.close()


def export_from_json(json_path: Path, out_xml: Path) -> int:
    entries = json.loads(json_path.read_text(encoding="utf-8"))
    count = 0
    with out_xml.open("w", encoding="utf-8") as out:
        write_xml_header(out)
        for entry in entries:
            senses = [
                (
                    s.get("partOfSpeech", "definition"),
                    s.get("englishDefinition", ""),
                    s.get("exampleSentence", ""),
                    s.get("chineseMeaning", ""),
                )
                for s in entry.get("senses", [])
            ]
            derivatives = [d["word"] for d in entry.get("derivatives", []) if d.get("word")]
            phrases = [
                (p["text"], p.get("englishMeaning", ""), p.get("chineseMeaning", ""))
                for p in entry.get("phrases", [])
                if p.get("text")
            ]
            write_entry(
                out=out,
                entry_index=count,
                word=entry["word"],
                phonetic=entry.get("phoneticUS", ""),
                pos_chinese={},
                senses=senses,
                derivatives=derivatives,
                synonyms=entry.get("synonyms", []),
                antonyms=entry.get("antonyms", []),
                phrases=phrases,
                lemmas=derivatives,
            )
            count += 1
        out.write("</d:dictionary>\n")
    return count


def main() -> None:
    parser = argparse.ArgumentParser(description="Export Lexa dictionary to Apple Dictionary Services XML.")
    parser.add_argument("--db", type=Path, default=DEFAULT_DB, help="Source SQLite DB path")
    parser.add_argument("--json", type=Path, default=None, help="Source JSON seed path (overrides --db)")
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR, help="Output directory")
    parser.add_argument("--limit", type=int, default=0, help="Export top N entries (0 = all)")
    args = parser.parse_args()

    args.out_dir.mkdir(parents=True, exist_ok=True)
    out_xml = args.out_dir / "LexaDictionary.xml"

    if args.json:
        count = export_from_json(args.json, out_xml)
        source_desc = str(args.json)
    elif args.db.exists():
        count = export_from_sqlite(args.db, out_xml, limit=args.limit)
        source_desc = str(args.db)
    else:
        count = export_from_json(DEFAULT_JSON, out_xml)
        source_desc = str(DEFAULT_JSON)

    (args.out_dir / "LexaDictionary.css").write_text(CSS_CONTENT, encoding="utf-8")
    (args.out_dir / "LexaInfo.plist").write_text(INFO_PLIST, encoding="utf-8")
    print(f"Exported {count} entries from {source_desc} -> {args.out_dir}")


if __name__ == "__main__":
    main()

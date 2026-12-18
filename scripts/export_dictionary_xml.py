#!/usr/bin/env python3
"""Exports Sources/LexaCore/Resources/dictionary.json to Apple Dictionary Services XML.

Build the resulting bundle into ~/Library/Dictionaries/Lexa.dictionary using
Apple's Dictionary Development Kit (from Additional Tools for Xcode):
  python3 scripts/export_dictionary_xml.py
  <DDK>/bin/build_dict.sh "Lexa" dist/dictionary/LexaDictionary.xml \
      dist/dictionary/LexaDictionary.css dist/dictionary/LexaInfo.plist
"""

import html
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC_JSON = ROOT / "Sources" / "LexaCore" / "Resources" / "dictionary.json"
OUT_DIR = ROOT / "dist" / "dictionary"


def esc(text: str) -> str:
    return html.escape(text, quote=True)


def main() -> None:
    entries = json.loads(SRC_JSON.read_text(encoding="utf-8"))
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    xml_lines = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<d:dictionary xmlns="http://www.w3.org/1999/xhtml" '
        'xmlns:d="http://www.apple.com/DTDs/DictionaryService-1.0.rng">',
    ]

    for entry in entries:
        word = entry["word"]
        word_id = f"lexa_{word.lower().replace(' ', '_')}"
        phonetic = entry.get("phoneticUS", "")

        xml_lines.append(f'  <d:entry id="{esc(word_id)}" d:title="{esc(word)}">')
        xml_lines.append(f'    <d:index d:value="{esc(word)}"/>')
        for deriv in entry.get("derivatives", []):
            xml_lines.append(f'    <d:index d:value="{esc(deriv["word"])}"/>')

        xml_lines.append(f'    <h1>{esc(word)}</h1>')
        if phonetic:
            xml_lines.append(f'    <span class="pr">US {esc(phonetic)}</span>')

        for sense in entry.get("senses", []):
            pos = esc(sense["partOfSpeech"])
            defn = esc(sense["englishDefinition"])
            ex = esc(sense.get("exampleSentence", ""))
            zh = esc(sense.get("chineseMeaning", ""))
            xml_lines.append('    <div class="sense">')
            xml_lines.append(f'      <span class="pos">{pos}</span> ')
            xml_lines.append(f'      <span class="def">{defn}</span>')
            if zh:
                xml_lines.append(f'      <div class="zh">{zh}</div>')
            if ex:
                xml_lines.append(f'      <div class="ex">{ex}</div>')
            xml_lines.append('    </div>')

        synonyms = entry.get("synonyms", [])
        antonyms = entry.get("antonyms", [])
        if synonyms:
            xml_lines.append(f'    <div class="rel"><b>Synonyms:</b> {esc(", ".join(synonyms))}</div>')
        if antonyms:
            xml_lines.append(f'    <div class="rel"><b>Antonyms:</b> {esc(", ".join(antonyms))}</div>')

        phrases = entry.get("phrases", [])
        if phrases:
            xml_lines.append('    <div class="phrases"><b>Phrases</b>')
            for phrase in phrases:
                xml_lines.append(
                    f'      <div><span class="ph">{esc(phrase["text"])}</span>: '
                    f'{esc(phrase["englishMeaning"])} '
                    f'<span class="zh">({esc(phrase.get("chineseMeaning", ""))})</span></div>'
                )
            xml_lines.append('    </div>')

        xml_lines.append(f'    <div class="footer"><a href="lexa://lookup?word={esc(word)}">Open in Lexa</a></div>')
        xml_lines.append('  </d:entry>')

    xml_lines.append('</d:dictionary>')

    (OUT_DIR / "LexaDictionary.xml").write_text("\n".join(xml_lines), encoding="utf-8")
    (OUT_DIR / "LexaDictionary.css").write_text(
        "@charset \"UTF-8\";\n"
        "h1 { font-size: 150%; margin-bottom: 0.2em; }\n"
        ".pr { color: #666; font-family: monospace; display: block; margin-bottom: 0.6em; }\n"
        ".pos { color: #0a66c2; font-weight: 600; font-size: 85%; text-transform: uppercase; }\n"
        ".sense { margin-bottom: 0.6em; }\n"
        ".zh { color: #555; font-size: 92%; }\n"
        ".ex { color: #666; font-style: italic; font-size: 92%; }\n"
        ".rel, .phrases { margin-top: 0.5em; font-size: 92%; }\n"
        ".ph { font-weight: 600; }\n"
        ".footer { margin-top: 0.8em; font-size: 88%; }\n",
        encoding="utf-8",
    )
    (OUT_DIR / "LexaInfo.plist").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
        '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
        '<plist version="1.0">\n<dict>\n'
        '  <key>CFBundleDevelopmentRegion</key><string>en</string>\n'
        '  <key>CFBundleIdentifier</key><string>com.lexa.dictionary.system</string>\n'
        '  <key>CFBundleName</key><string>Lexa</string>\n'
        '  <key>CFBundleShortVersionString</key><string>1.0</string>\n'
        '  <key>DCSDictionaryManufacturerName</key><string>Lexa</string>\n'
        '  <key>DCSDictionaryFrontMatterReferenceID</key><string>front_back_matter</string>\n'
        '</dict>\n</plist>\n',
        encoding="utf-8",
    )
    print(f"Exported {len(entries)} entries to {OUT_DIR}")


if __name__ == "__main__":
    main()

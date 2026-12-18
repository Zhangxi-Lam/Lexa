# Lexa Design Doc

## Overview
Lexa is a native macOS English dictionary app designed initially for Chinese-speaking learners. 

## Features

### 1. Word Search
- **Input & Lookup**
  - English-only lookup for v1: search by English word or phrase (including inflected forms such as *running* → *run*).
  - As-you-type autocomplete suggestions and tolerance for minor typos.
  - Recent search history for quick re-lookup.
- **Entry Details**
  - **Phonetic symbols & audio**: US (AmE) IPA transcription and one-click audio playback.
  - **English meanings & examples**: Definitions organized by part of speech (noun, verb, adjective, etc.), each paired with at least one natural example sentence highlighting the target word.
  - **Derivatives**: Related word forms with part-of-speech labels (e.g., *create* → *creation*, *creative*, *creatively*); each derivative is clickable to jump to its entry.
  - **Synonyms & antonyms**: Related words with similar or opposite meanings, clickable to jump to their entries.
  - **Phrases & collocations**: Common phrases, phrasal verbs, and idioms with meanings and example sentences; clickable where entries exist.
  - **Chinese meaning (with hide option)**: Concise Chinese translations aligned to each meaning/part of speech. Users can hide or reveal Chinese meanings via a global preference and a quick per-entry toggle to support English-first comprehension.

### 2. Favorites
- **Save & Unsave**: One-click (and keyboard-shortcut) toggle to add or remove a word from the Favorites list directly from its entry.
- **Flat Favorites List (v1)**: A single list of saved words with quick preview (word, phonetic symbol, brief definition respecting the hide-Chinese setting), search, sort (e.g., recently added, alphabetical), and click through to the full entry.

### 3. Access & Entry Points
- **Standard App Window**: Main macOS window for searching, reading full entries, browsing search history, and managing Favorites.
- **Force Click Lookup**: Support macOS trackpad Force Click (Look Up) to inspect a word directly from other apps, with a clear path to open the full entry in Lexa.

## Out of Scope for v1
- UK (BrE) phonetics and audio
- Chinese-to-English search
- Custom wordbooks/tags, personal notes, and Favorites export (e.g., CSV/Anki)
- Exam/frequency tags (e.g., CET-4/6, IELTS, TOEFL, GRE, Oxford 3000)
- Global hotkey panel and menu bar popover

## Architecture
Lexa is a fully offline, two-target Swift Package targeting macOS 14+ (`LexaCore` for lookup/state logic and `LexaApp` for the SwiftUI + AppKit UI). No network access or macOS Dictionary Services fallback is required.

```mermaid
flowchart LR
    subgraph Build["Offline Data Pipeline"]
        Kaikki["Kaikki (Wiktionary JSONL)"]
        ECDICT["ECDICT CSV"]
        Seed["dictionary.json (curated seed)"]
        Script["build_dictionary_db.py"]
        Script --> SQLite
        Kaikki --> Script
        ECDICT --> Script
        Seed --> Script
    end

    subgraph Entry["Entry Points"]
        Win["Main Window (SwiftUI)"]
        FC["Force Click / Services / lexa://"]
    end

    subgraph App["LexaApp"]
        Services["LexaServicesHandler"]
        Model["AppModel"]
        Panel["QuickLookupPanel"]
        Audio["PronunciationPlayer (en-US)"]
    end

    subgraph Core["LexaCore"]
        Dict["DictionaryService"]
        SQLRepo["SQLiteDictionaryStore"]
        Lemma["LemmaNormalizer"]
        Fuzzy["FuzzyMatcher"]
        Store["UserStateStore"]
    end

    subgraph Data["Local Storage & System"]
        SQLite["lexa.sqlite (bundled)"]
        State["user_state.json"]
        TTS["AVSpeechSynthesizer"]
    end

    Win --> Model
    FC --> Services --> Panel --> Model
    Model --> Dict
    Model --> Store
    Model --> Audio --> TTS
    Dict --> SQLRepo --> SQLite
    Dict --> Lemma
    Dict --> Fuzzy
    Store --> State
```

- **Data sources**: Built offline via `scripts/build_dictionary_db.py` from **Kaikki/Wiktionary** (English senses by POS, US IPA, examples, derivatives, synonyms/antonyms, phrases) and **ECDICT** (concise Chinese translations and inflection/lemma mappings), with curated seed entries taking priority. Chinese glosses are stored per sense when available and per part of speech (`posChinese`) otherwise.
- **Licensing note**: ECDICT is MIT-licensed; Wiktionary/Kaikki is CC BY-SA (include attribution when distributing a bundled full corpus).
- **Lookup pipeline** (English-only for v1, 100% offline): `exact` → `lemmas` table / `LemmaNormalizer` → `phrase_index` exact → indexed `prefix` → length-bucketed Damerau-Levenshtein `fuzzy` match.
- **Force Click & Quick Lookup**: In-app chips trigger stage-2 trackpad pressure via `ForceClickOverlay` (AppKit); cross-app lookups use `NSServices` (*Look Up in Lexa*) and `lexa://lookup?word=...` to open a floating `NSPanel`. For native system-wide Force Click **Look Up**, `scripts/export_dictionary_xml.py` exports entries to Apple Dictionary Services XML.
- **Pronunciation**: Uses `AVSpeechSynthesizer` with the `en-US` voice offline for both headwords and example sentences.

## Data Model

```mermaid
erDiagram
    WORD_ENTRY ||--|{ SENSE : contains
    WORD_ENTRY ||--o{ DERIVATIVE : links
    WORD_ENTRY ||--o{ PHRASE : includes
    WORD_ENTRY ||--o{ LEMMA_MAP : resolves
    USER_STATE_SNAPSHOT ||--o{ FAVORITE_ITEM : stores
    USER_STATE_SNAPSHOT ||--o{ HISTORY_ITEM : logs
    USER_STATE_SNAPSHOT ||--|| USER_PREFERENCES : configures

    WORD_ENTRY {
        string word PK
        string phoneticUS
        string posChinese "JSON map by POS"
        string synonyms "relations table"
        string antonyms "relations table"
        string source "bundled | ecdict | kaikki"
        int freqRank "optional"
    }
    SENSE {
        string partOfSpeech
        int senseOrder
        string englishDefinition
        string exampleSentence
        string chineseMeaning "optional"
    }
    DERIVATIVE {
        string word
        string partOfSpeech
    }
    PHRASE {
        string text
        string englishMeaning
        string exampleSentence
        string chineseMeaning
    }
    LEMMA_MAP {
        string inflected PK
        string baseWord FK
    }
    FAVORITE_ITEM {
        string word PK
        date addedAt
    }
    HISTORY_ITEM {
        string word PK
        date lookedUpAt
    }
    USER_PREFERENCES {
        bool hideChineseByDefault
        float speechRate
    }
```

- **Dictionary data**: `Sources/LexaCore/Resources/lexa.sqlite` (read-only bundled SQLite database using system `SQLite3`; `Sense` items are grouped by `partOfSpeech` via `WordEntry.senseGroups`).
- **User state**: `~/Library/Application Support/Lexa/user_state.json` (atomic JSON writes via `UserStateStore`; history is deduplicated and capped at 50 entries; Favorites is a flat list).

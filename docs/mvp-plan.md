# Kotonoha — macOS menu bar app (MVP)

## Context
The user (new-grad engineer at Loglass, learning Japanese for work) currently runs a manual pipeline: text → AI → top kotoba → sentences → PDF → Chrome → Yomitan → Anki. The new flow cuts this to: copy a word → explanation → add to Anki. Only the word is sent to the AI, never work sentences.

Decisions confirmed by the user:
- **Native macOS app, SwiftUI**, living in the **menu bar with a global hotkey**
- Card structure: a **new app-made note type**, one note → JP→EN and/or EN→JP card
- **One fixed deck**, created automatically if missing
- **Words only** as input; local, single user
- A **Library** window to search, view, edit and delete words; **Anki is the only store** ([ADR 0001](adr/0001-anki-is-the-only-store.md))
- **Dictionary first, AI explains** ([ADR 0002](adr/0002-dictionary-first-ai-explains.md)): facts come from local JMdict; Claude (through the user's Claude Code login) only writes the explanation
- **Teammates install it too**: clone + `scripts/install.sh`; everyone uses Claude Code, so no API keys

Environment checked: macOS 26.7 arm64, **Command Line Tools only (no Xcode)**, Swift 6.3.3, no Go. Build with SwiftPM from the terminal and package the `.app` with a script. Project in a new directory `~/projects/Kotonoha` (not the unrelated `101-tutorial` repo).

## User flow
```
Copy a word anywhere (⌘C) → press ⌥Space
  → floating panel opens with the copied text and looks it up in JMdict at once (<0.1 s):
    Word, Reading, Meaning, part of speech, Formality level
  → several entries (生物: せいぶつ / なまもの) → pick one (common first, first preselected)
  → Claude fills Hint, Usage, Scenarios, Example, Formality note automatically (~3–5 s, progress shown)
  → edit anything → ☑ JP→EN ☑ EN→JP → [Add to Anki] (⌘Return) → 1 note, 1–2 cards in Japanese::Kotoba
Not in JMdict → "Ask AI anyway" (full AI explanation, ~10 s); never sent automatically
JMnedict name (surname, company…) → shown as a name, not explained
```
The hotkey uses Carbon `RegisterEventHotKey` and reads `NSPasteboard`. **Neither needs Accessibility permission**, which avoids TCC/MDM trouble on the managed Mac. The panel also opens at launch, and from the menu bar menu (dictionary icon), because on a full menu bar the icon can sit under the notch.

## Sensitive-data guard (input boundary)
Before any lookup, reject input that looks like more than a word: longer than 30 characters, containing a newline, or containing `。`/`、`. The panel then shows "Words only — edit down to the word." This keeps an accidental ⌘C of a work sentence from being sent.

Also reject input with no kana or kanji ("Japanese words only"). English → Japanese lookup is out of scope.

Claude receives only the Word and its dictionary entry (Reading, part of speech, senses). Enrichment starts automatically only for words found in JMdict; unknown words, which is where client names and internal codenames end up, are sent only when the user clicks "Ask AI anyway". The panel footer says "Only the word and its dictionary entry are sent to Claude."

## Word identity
- The note's **Word is the JMdict headword** found for the copied text: exact match, then a small rule-based de-inflector (`伺いました` → `伺う`, `書かれました` → `書く`), then the longest dictionary prefix followed only by hiragana (`検討させていただきます` → `検討`, `対応できません` → `対応`). する-verbs keep the noun headword (`検討`). The hiragana-only rule stops `ログラス` from matching `ログ`. macOS `NLTagger` gives no Japanese lemmas (checked 2026-11-15), so this is done in code.
- **Reading** is the first JMdict reading that applies to that kanji form; homographs are separate entries the user picks from.
- A duplicate is **Word + Reading**. Same Word with a different Reading is a different note: the panel shows "Same word with another reading in Anki" but Add stays enabled.
- A card can be added even if the AI part fails (dictionary fields only).

## Library
A regular window opened from the menu bar item **"Open Library…"**. The ⌥Space panel stays capture-only.

- **Source:** every note of note type `Kotoba (JP⇄EN)` (not filtered by the `kotobabar` tag, which only marks origin). Read/written live via AnkiConnect; no local database (ADR 0001). Anki closed → "Anki not running", list empty.
- **List:** columns Word, Reading, Meaning, Directions, Added. Search over Word / Reading / Meaning. Newest first. No learning stats.
- **Detail:** every Explanation field editable. Editing Word or Reading re-runs the Word + Reading duplicate check. "Explain again" regenerates fields. Nothing is written to Anki until **Save**. "Open in Anki" (`guiBrowse`) for review history.
- **Card directions:** can be **added** (set `JPEN`/`ENJP` to `"y"` → Anki generates the card). Not removed from the Library: the detail view says "Remove in Anki". Verified 2026-11-15: emptying the field leaves the old card in place (cleanup is Anki's Tools → Empty Cards), and setting it to `"y"` via `updateNoteFields` generates the new card immediately.
- **Delete:** one note at a time, after "Delete 稟議 and its 2 cards? Review history is lost." No undo.

## Architecture / files
```
Kotonoha/
  Package.swift                 # executable target, macOS 14+
  Sources/Kotonoha/
    AppDelegate.swift           # @main, NSStatusItem, ⌥Space, floating panel, LSUIElement app
    HotKey.swift                # Carbon RegisterEventHotKey wrapper (⌥Space)
    PanelView.swift             # SwiftUI panel: lookup, entry picker, editable fields, AI progress, Add, setup problems
    PanelModel.swift            # @Observable state: lookup → enrich → edit → add; setup checks
    WordsOnlyRule.swift         # input guard (sensitive-data boundary)
    DictionaryStore.swift       # read-only SQLite (JMdict + JMnedict)
    DictionaryEntry.swift       # entry model, reading per kanji form, Meaning, Formality level from misc tags
    WordLookup.swift            # exact → de-inflection → hiragana-suffix prefix match; Deinflector
    ClaudeCodeClient.swift      # `claude -p` runner: enrich (Haiku) and full explain (Opus); locate + login check
    ExplanationPrompt.swift     # prompts, full-explain schema, parsing/validation, Enrichment
    Explanation.swift           # Explanation, FormalityLevel, bold-example split
    AnkiClient.swift            # URLSession → AnkiConnect http://127.0.0.1:8765
    AnkiNote.swift              # Explanation → escaped Anki field values
    NoteType.swift              # model name, fields, 2 templates, CSS
    LibraryView.swift / LibraryModel.swift   # Library window: list + toolbar search + detail editor
    SettingsView.swift / Settings.swift      # AI toggle, Checked decks, Known-word decks, word fields; Known-words cache
    E2E.swift                   # end-to-end mode (-E2EOutput): scripted lookups/add/library through real windows
  Resources/Info.plist          # LSUIElement=true, NSAllowsLocalNetworking=true
  scripts/install.sh            # build → ~/Applications, download dictionary on first run, open app
  scripts/build-dictionary.py   # jmdict-simplified JSON → ~/Library/Application Support/Kotonoha/dictionary.sqlite
  scripts/bundle.sh             # swift build -c release → build/Kotonoha.app, ad-hoc codesign (-s -)
  scripts/test.sh               # swift test with Command Line Tools' Testing framework paths
  scripts/e2e.sh, e2e_check.py  # runs the app's E2E mode (AI off / on / Anki down), checks results and timings
  README.md                     # teammate install and usage, data licenses
  CLAUDE.md                     # toolchain constraints and commands for Claude Code
  Tests/KotonohaTests/         # guard, lookup/de-inflection (fixture DB), parsing, Anki encoding, card sync; Live suite
```
- No API key and no secrets anywhere: Claude access is the user's own Claude Code login.
- No App Sandbox (not distributed through the App Store), so outgoing network calls and running `claude` need no entitlements.
- The dictionary (93 MB, built in ~20 s from ~25 MB of downloads) lives outside the repo; JMdict/JMnedict are CC BY-SA 4.0 (EDRDG) and credited in the README.

## Status (2026-11-15)
The MVP below is built: panel, minimal card, Tatoeba examples, AI on/off, i+1 examples, deck-aware duplicates, Settings, Library. Verified by 45 unit tests, live tests and `scripts/e2e.sh` (AI off, AI on, Anki unreachable: all checks pass).

| Measured | Result |
|---|---|
| Dictionary result (AI off) | max 3 ms, median < 1 ms |
| Duplicate check across Checked decks | max ~200 ms, median ~60 ms |
| i+1 example (AI on, 4,814 Known words) | median 1.8 s; 8–9 of 10 under 3 s; slowest ~4 s |
| Ask AI (word not in JMdict, Opus 5.5) | 5–11 s |
| JMdict coverage of the user's ログラス deck | 97% of words; 67% have a Tatoeba example |

Why the i+1 tail exceeds 3 s: Haiku 5.5 sometimes decides to think (~500 tokens) before writing. Claude Code exposes no way to switch that off reliably; `alwaysThinkingEnabled: false` plus `MAX_THINKING_TOKENS=0` cut it from most calls but not all. The panel shows the Tatoeba example instantly, so the wait is never blank. Putting the reply format and a filled-in sample in the user message (not the system prompt) fixed Haiku's format errors (8/8 correct).

Search as you type (added 2026-11-15): the panel looks up 250 ms after typing pauses (lookup ~1 ms); with AI on, Claude is asked only after the text has been still for another 650 ms, so half-typed words never reach Claude. Return looks up immediately. Typing never shows "Japanese words only" for romaji still in the input method.

Menu bar icon: on a full menu bar a new status item lands under the MacBook notch. The app now starts the icon 260 pt from the right edge (undocumented `NSStatusItem Preferred Position <autosave name>` default); ⌘-dragging it overwrites that.

Also found and fixed during testing: the model sometimes bolds the wrong word (re-marked or rejected in code), Haiku occasionally drops the `EXAMPLE:` label (parser tolerates it), usually-kana words (ありがとう) showed their rare kanji spelling, and `.fullSizeContentView` on the self-sizing panel crashed the app with a layout loop.

## Speed redesign: minimal card, optional AI, i+1, deck-aware duplicates (decided 2026-11-15)
This supersedes the earlier "Claude fills Usage / Scenarios / Formality note automatically" flow. See [ADR 0003](adr/0003-ai-optional-minimal-card.md).

### Example sentences come from Tatoeba
- JMdict's companion download `jmdict-examples-eng` (14 MB, jmdict-simplified) attaches Tatoeba sentence pairs (Japanese + English) to senses. `scripts/build-dictionary.py` adds it to the SQLite file.
- The Example is the first Tatoeba sentence for the chosen entry. The Word is bolded where it appears; when the sentence uses an inflected form the dictionary form won't match, so the app falls back to bolding the longest matching prefix, or no bold.
- No Tatoeba sentence and AI off → the card has no Example. Measured on the user's ログラス deck: 67% of its words have a Tatoeba sentence.
- Tatoeba is CC BY 2.0 FR; credit it in the README next to JMdict.

### AI on/off setting (default: off)
- **Off:** dictionary + Tatoeba only. Everything appears instantly and nothing is sent to Claude; Claude Code isn't required.
- **On:** the Example is the i+1 example below, and Claude also writes the Hint when EN→JP is ticked. "Ask AI anyway" for words not in JMdict is only offered when AI is on.

### Minimal card
- Fields shown: **Word, Reading, Formality level, Meaning** (JMdict) and **Example** with its translation behind "Show translation".
- Usage, Scenarios and Formality note are dropped from the card and the panel.
- **Directions:** JP→EN is the only default; EN→JP is opt-in. Without a Hint, EN→JP is ambiguous for words that share a gloss (`承認`/`了承`/`許可` = "approval"), so the Hint is written only when AI is on and EN→JP is ticked.

### i+1 example (AI on)
Claude writes one example where every word except the target is a Known word.
- **Known words:** the word field of *started* (not new) cards in the decks chosen in Settings, plus every card in decks marked "treat all as known" (default on for Ankidrone N5 and N4, which the user hasn't started but knows). For this user that is roughly 3,500 words.
- Vocabulary only; grammar isn't checked.
- **Speed (measured):** the 4,814-word list is ~21k tokens, cached by Claude Code after the first call. The list size barely matters; thinking does (see Status). No subset needed.
- The known-word list is built from AnkiConnect (`findCards "deck:…" -is:new` → `cardsInfo`/`notesInfo`) and refreshed at most once a day or on demand. It contains only the user's own study vocabulary, never work text.

### Deck-aware duplicate check
- **Checked decks** are chosen in Settings. Default: every deck with at least one started card, plus Kotonoha's own deck. For this user: Ankidrone N3 and N2, Sentence Mining, ログラス, JLPT Sensei N3 Grammar, Japanese::Kotoba. Unstarted decks (Ankidrone N5, N4, N1) are excluded, so a word that exists only there can still be added.
- Within a checked deck, **every card counts**, including new ones.
- A match shows "Already in <deck>" and **blocks** Add.
- **Word field per note type** is auto-detected (a field named like `VocabKanji`, `Word`, `Expression`, `Vocab`), with an override in Settings. Both the duplicate check and the Known words use it. Ankidrone's note type uses `VocabKanji`.

### Settings window
AI on/off · Checked decks · Known-word decks and "treat all as known" · Word field per note type · (later) app language and Japanese explanation mode.

### What changes in the current code
- `ExplanationPrompt`/`ClaudeCodeClient`: enrichment becomes the i+1 example (+ optional Hint) instead of five fields.
- `build-dictionary.py`, `DictionaryStore`, `DictionaryEntry`: Tatoeba examples.
- `AnkiClient`: deck list with started/new counts, model field names, known-word extraction, multi-deck duplicate query.
- `PanelView`/`PanelModel`: minimal result, AI-off path, "Already in <deck>".
- New `Settings` storage (UserDefaults) and window.
- Note type: the templates become minimal. The note type `Kotoba (JP⇄EN)` already exists in the user's Anki with the old 12 fields; update its templates and CSS in place (`updateModelTemplates`, `updateModelStyling`) and leave the unused fields, rather than migrating notes. `preview.html` and `NoteType.swift` change together.

## Note type `Kotoba (JP⇄EN)` (created on launch if missing)
Fields: `Word, Reading, Meaning, Hint, Usage, Scenarios, FormalityLevel, FormalityNote, Example, ExampleEN, JPEN, ENJP`

- One Example per note. Claude wraps the Word **as it appears in the sentence** (often inflected) in `<b>…</b>`; the app rejects an example without exactly one `<b>` span.
- No furigana and no romaji anywhere. Claude is told to use common vocabulary around the Word in the example.
- At most 2 Scenarios, stored as an HTML list in one field.
- `FormalityLevel` is one of `Casual`, `Neutral`, `Polite`, `Humble`, `Respectful` (enum in the JSON schema), shown as a colored badge. `FormalityNote` is free text.
- `JPEN`/`ENJP` hold `"y"` or are empty, so Anki generates only the ticked cards.

### Card layout
Templates and CSS: [card-design/preview.html](card-design/preview.html) (open in a browser; light/dark toggle). `NoteType.swift` ships the same templates and CSS; `NoteTypeTests` fails if the two drift, so change both together.

| Card | Front | Back |
|---|---|---|
| JP→EN | Word only (large, centered) | Word, Reading · Meaning · Formality badge · Example (Word bold) · ▸ Show translation · ▸ Details (Usage, Scenarios, Formality note) |
| EN→JP | Meaning + Hint | Meaning (small) · Word, Reading · Formality badge · Example · ▸ Show translation |

- **Reveals are tap-only** (desktop + AnkiMobile + AnkiDroid): native `<details>`/`<summary>`, no hover, no custom JavaScript. Chosen over `{{hint:Field}}` because the label is customizable ("Show translation" instead of the field name). **Unverified:** `<details>` rendering on AnkiDroid/AnkiMobile; check on the phone.
- The Meaning is not hidden on the JP→EN back: Show Answer already reveals it.
- Style: centered, Hiragino Sans (Noto Sans CJK fallback on Android), Word ~48px, light + dark via Anki's `.nightMode` class.
- `Hint` disambiguates words sharing a gloss (`承認`/`了承`/`許可` = "approval"), e.g. "to a superior or client".

## AnkiConnect calls (`AnkiClient`)
The deck `Japanese::Kotoba` is hard-coded (no setting).

`version` (status) · `createDeck "Japanese::Kotoba"` · `modelNames` → `createModel` · `findNotes "note:Kotoba (JP⇄EN)" "Word:<w>"` then compare `Reading` (duplicate badge vs other-reading hint) · `addNote` (tag `kotobabar`). On launch: ensure the deck and note type exist; if Anki is closed, show "Anki not running" in the menu and panel.

Library: `findNotes "note:Kotoba (JP⇄EN)"` → `notesInfo` (Added = note ID, which is the creation time in ms) · `updateNoteFields` (Save, add direction) · `deleteNotes` · `guiBrowse "nid:<id>"`. Verified 2026-11-15 against AnkiConnect v6: `createDeck`, `modelNames`, `createModel`, `addNote`, `findNotes` with the escaped `Word:` query, `notesInfo`, `updateNoteFields`, `deleteNotes`. `updateNoteFields` and `deleteNotes` return `"result": null`, so `AnkiClient.decode` must accept a null result for them (it currently treats null as malformed).

## Claude call (`ClaudeCodeClient`)
Runs the local Claude Code CLI headless with the user's own login: `claude -p … --output-format json --system-prompt … --model … --effort … --tools "" --strict-mcp-config --setting-sources "" --no-session-persistence`, from the temp directory with stdin closed (otherwise the CLI waits 3 s for stdin), so no CLAUDE.md, hooks, plugins or MCP servers load. `claude` is found in the usual install paths, then via the user's login shell (npm/nvm/volta installs). `claude auth status` drives the "not logged in" setup message.

| Call | When | Model / effort | Output | Measured 2026-11-15 |
|---|---|---|---|---|
| Enrich | every JMdict word, automatically | `claude-haiku-5-5` / low | JSON in the reply text (prompted, then validated) | 2.7–4.5 s |
| Full explain | "Ask AI anyway" for words not in JMdict | `claude-opus-5-5` / medium | `--json-schema` → `structured_output` | ~10–13 s |

Model choice barely changed latency in benchmarks (Haiku/Sonnet/Opus all ~3–4 s for enrichment); the big wins were sending the dictionary entry instead of asking for everything, and avoiding the extra turn `--json-schema` adds. First text arrives ~1.1 s after the call starts, so "under 1 s" applies to the dictionary part only. Usage counts against each user's Claude plan. **Unconfirmed:** whether Loglass policy allows a personal tool to use the company Claude seat this way.

## Verification
1. `scripts/install.sh` → app in `~/Applications`, dictionary downloaded, panel opens; footer lists any missing setup (Claude Code, login, Anki/AnkiConnect, dictionary)
2. Anki open → the `Japanese::Kotoba` deck and `Kotoba (JP⇄EN)` note type appear (verified 2026-11-15)
3. Copy `稟議` → ⌥Space → dictionary fields appear at once; AI fields fill in within ~5 s
4. Add with both directions → Anki shows **1 note, 2 cards**; only JP→EN → 1 card (AnkiConnect side verified 2026-11-15)
5. `稟議` again → "Already in Anki"
6. Copy a sentence → blocked, nothing sent; copy `approval` → "Japanese words only"
7. `検討させていただきます` → Word `検討`; `伺いました` → `伺う` (fixture tests + live test against the real dictionary pass)
8. `生物` → two entries; pick なまもの → explanation for raw food; after adding せいぶつ, なまもの shows the other-reading hint
9. `ログラス` → "not in the dictionary", nothing sent until "Ask AI anyway"; `佐藤` → shown as a surname
10. Quit Anki → footer shows the Anki problem, Add disabled
11. Library (next): list, search, edit, add direction, delete
12. `scripts/test.sh` offline suite; `KOTONOHA_LIVE=1 scripts/test.sh --filter Live` for the real dictionary + Claude Code

## Risks / unverified
- AnkiConnect installed 2026-11-15 and reachable; MDM did not block it.
- MDM did not block the ad-hoc-signed app (skeleton launched 2026-11-15). The hotkey is still unconfirmed.
- On a full menu bar (MacBook notch) the dictionary icon is hidden; confirmed 2026-11-15 by counting status items. ⌥Space and the launch-time panel cover this.
- `<details>` reveals on AnkiMobile/AnkiDroid not yet checked on a phone.
- Sentence translation: the Japanese → English pack wasn't installed on the dev Mac, so real translations and their speed are unmeasured (the live test skips); offline behavior to be confirmed with Wi-Fi off.
- Open at login: whether macOS marks the SMAppService launch as a login-item launch (so no panel pops up) is unverified until the next login.
- ⌥Space may clash with another app's shortcut. Hard-coded for the MVP; configurable later.

## Planned features (built 2026-11-15)
All four are built. Decisions taken where the questions below were open: History keeps entries until cleared (a "Keep history" switch and Clear in Settings) and also keeps Ask-AI results; Japanese explanation mode needs AI and shows the English gloss as a secondary line; the app language is English or Japanese, following macOS by default.

### 1. Japanese explanation mode (日本語で説明) (built)
A setting that switches the Meaning and the Enrichment (Usage, Scenarios, Formality note, Hint, Example translation) to Japanese, for learning Japanese through Japanese.
- **Constraint:** JMdict has no Japanese definitions, only glosses in English and other European languages. There is no freely licensed Japanese–Japanese dictionary of comparable quality: 大辞林 and 広辞苑 are commercial, and Japanese Wiktionary (CC BY-SA) is patchy.
- Likely approach: keep JMdict for Word, Reading, part of speech and Formality level, and have Claude write a Japanese definition (語義) as part of the Enrichment. Meaning then becomes AI-written in this mode, which partly undoes ADR 0002 for that field; the English gloss could stay as a secondary line.
- The card needs Japanese labels and a Japanese EN→JP front, i.e. a "定義→語" card. New note-type fields or a second note type is an open question.
- **Open:** is the English gloss still shown in Japanese mode? Is the mode per user, or toggled per word?

### 2. History (lookup cache, separate from the Library) (built)
Every looked-up Word is stored locally with its finished Explanation. Looking it up again shows the stored result instantly, with no Claude call.
- **History ≠ Library.** The Library is notes in Anki, the words you chose to study. History is everything you looked up, added or not.
- Storage: a local SQLite file in `~/Library/Application Support/Kotonoha/`, keyed by Word + Reading. ADR 0001 ("Anki is the only store") covers notes, not lookups. History is a cache, but the ADR should say so explicitly when this is built.
- Needs a History list (search, re-open, add to Anki, delete, clear all) and a "Regenerate" action for a stale or bad explanation.
- **Open:** does the cache also serve the "Ask AI anyway" results for unknown words? How long are entries kept: forever, or until cleared? History stores what you looked up on your own Mac; is that acceptable under company policy?

### 3. App language setting (default: system language) (built)
The app's own UI (buttons, labels, messages) is localized, following the macOS language by default, with an override in Settings.
- Languages: English and Japanese to start.
- This is separate from feature 1, which changes the explanation language, not the UI.
- **Open:** which languages besides English and Japanese? Should the explanation language default to match the UI language?

### 4. Each lookup opens a new panel (built 2026-11-15)
A new lookup opens a new panel instead of replacing the current one, so earlier explanations stay on screen to compare or re-read.
- New panels cascade from the previous one. Esc closes the front panel; a "Close all" action is needed.
- Cap the number of open panels (for example, the oldest closes after 5) so they don't pile up unnoticed.
- Each panel owns its own lookup and AI call, so a slow Claude call in one doesn't block another.
- Built: cap 5 (oldest closes), the same word focuses its existing panel, an empty front panel is reused, typing in a panel refines that panel, "Close All Panels" in the menu bar menu (dictionary icon). Shared state (setup, decks, Known words, Claude Code) lives in `AppState`; each panel has its own `PanelModel`.

### 5. Extracting words from a sentence (built 2026-11-15, [ADR 0004](adr/0004-sentences-extracted-locally.md))
A copied sentence (or a panel's Example, via "Words in this sentence") opens a list of its dictionary words, found on this Mac. Words already in Anki or Known are unticked; up to 5 open as panels (each its own Claude call with AI on). The sentence is never sent or saved; words opened from it skip History.

### 6. Read selected text on ⌥Space (built, then removed 2026-11-15, [ADR 0005](adr/0005-accessibility-opt-in-and-local-signing.md))
Removed: it didn't work in some apps and the Accessibility permission kept having to be granted again (every new signature or bundle ID). ⌥Space reads the clipboard only, which needs no permission.

### 7. Phrases that aren't one word (fixed 2026-11-15)
Search field: grows to 3 lines for long sentences, then scrolls; word lists over 10 scroll at about 10 rows.
Short text with no 。/、 (ログラスで成長させたい能力, 成長させたい能力) used to be looked up as one word and showed "not found". Now: a saved Ask-AI result wins; otherwise the words in it are listed (成長, 能力); otherwise "not found". **Guard:** only a single word is ever sent to AI whole. A phrase whose dictionary words are joined by hiragana (particles, inflections: ログラスで成長させたい能力) is a sentence and can't be asked about as a whole, only its words opened. A kanji/katakana compound (未学習) or text with no dictionary words in it (ログラス) counts as one word and can be asked. Dictionary matches that cut through a katakana run (ログ inside ログラス) are ignored, so unknown katakana names aren't chopped into fragments.

### 8. Sentence translation on this Mac (built 2026-11-15, [ADR 0006](adr/0006-sentences-translated-on-device.md))
A sentence or phrase also shows its English translation above the word list, from Apple's on-device Translation framework only (macOS 26; never AI, never saved). Missing Japanese → English pack: a Download button opens System Settings → Language & Region and the panel translates once it's installed. Follows "Hide example translations".

### 9. Open at login (built 2026-11-15)
Registered as a login item (`SMAppService.mainApp`) on the first launch of the installed app, never from `build/` or E2E runs; Settings → General → "Open at login" turns it off, and that choice sticks. Started at login, it doesn't show the launch panel.

### 10. Renamed to Kotonoha (2026-11-15)
The app was KotobaBar. New bundle ID `dev.kotonoha.Kotonoha`, data in `~/Library/Application Support/Kotonoha`, signing identity "Kotonoha Local". On first launch, `LegacyMigration` copies the old settings and moves the old data folder; `install.sh` removes `KotobaBar.app`. The Anki deck, note type and tag keep their names (`Japanese::Kotoba`, `Kotoba (JP⇄EN)`, `kotobabar`) so existing cards stay together. Menu bar and app icon: the `character.book.closed.ja` dictionary symbol (app icon drawn by `scripts/make-icon.swift`).

### 11. Customizable deck (built 2026-11-15, [ADR 0007](adr/0007-customizable-deck-moves-only-own-cards.md))
Settings → Kotonoha deck: group (existing deck or top level) + name; default `Japanese::Kotonoha`. Changing it moves only Kotonoha's note type's cards; an existing deck with other cards asks first; the old deck is removed only if Kotonoha created it and it's empty with no subdecks. Users on the old default get `Japanese::Kotoba` → `Japanese::Kotonoha` once.

### Built alongside
- Words with several entries (の: 乃, 野…): each picked entry's AI example keeps running in the background when another entry is picked, so switching back shows it finished instead of starting over. A failed call keeps the dictionary example; Regenerate retries.
- Long words (ソフトウェアエンジニア) get their own header line and shrink to fit instead of breaking mid-word; a reading identical to the word is hidden.
- Measured (E2E, 2026-11-15): extraction 3–16 ms per sentence; reopening from History < 1 ms with no Claude call; i+1 example median 1.5–1.9 s, 32 of 33 under 3 s across three AI runs (slowest 4.5 s); dictionary result ≤ 1.3 ms.

## Out of scope (later)
Online version, extracting words from long text (over 300 characters), English → Japanese lookup, TTS audio, duplicate checks against Yomitan notes, choosing a deck, launch at login. Library: learning stats, bulk delete, removing a card direction, undo, offline access.

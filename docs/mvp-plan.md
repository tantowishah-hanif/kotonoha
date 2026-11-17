# Kotonoha — macOS menu bar app (MVP)

The MVP is the core: copy a word, look it up, add a minimal card to Anki, with an optional AI example. It describes the app as built (2026-11-15). Features added later are recorded as decisions in [adr/](adr/).

## Context
The user (new-grad engineer at a Japanese company, learning Japanese for work) used to run a manual pipeline: text → AI → top kotoba → sentences → PDF → Chrome → Yomitan → Anki. Kotonoha cuts this to: copy a word → dictionary result → add to Anki. Work sentences are never sent to AI.

Decisions confirmed by the user:
- **Native macOS app, SwiftUI**, living in the **menu bar with a global hotkey** (⌥Space)
- Card structure: an **app-made note type**, one note → JP→EN and/or EN→JP card
- **One Kotonoha deck** (default `Japanese::Kotonoha`), created automatically if missing
- **Words only** go to AI; local, single user
- A **Library** window to search, view, edit and delete words; **Anki is the only store for notes** ([ADR 0001](adr/0001-anki-is-the-only-store.md))
- **Dictionary first** ([ADR 0002](adr/0002-dictionary-first-ai-explains.md)): facts come from local JMdict, examples from Tatoeba
- **AI optional, minimal card** ([ADR 0003](adr/0003-ai-optional-minimal-card.md)): AI is off by default; with it on, Claude writes only the i+1 example and the Hint
- **Teammates install it too**: clone + `scripts/install.sh`; Claude access is each user's own Claude Code login, so no API keys

Environment: macOS 26.7 arm64, **Command Line Tools only (no Xcode)**, Swift 6.3.3. Built with SwiftPM from the terminal; the `.app` is packaged by a script.

## User flow
```
Copy a word anywhere (⌘C) → press ⌥Space
  → floating panel looks the copied text up in JMdict at once (~1–3 ms):
    Word, Reading, Meaning, Formality level, and (AI off) a Tatoeba example (Word bold)
  → several entries (生物: せいぶつ / なまもの) → pick one (common first, first preselected)
  → AI on: the example area shows progress until the i+1 example arrives (~1.4 s median); Tatoeba only if
    the call fails; a tag says which one is shown
  → ☑ JP→EN (default) ☐ EN→JP → [Add to Anki] (⌘Return) → 1 note, 1–2 cards in the Kotonoha deck
Not in JMdict → with AI on, "Ask AI" (full AI explanation, 5–11 s); never sent automatically
JMnedict name (surname, company…) → shown as a name, not explained
```
The hotkey uses Carbon `RegisterEventHotKey` and reads `NSPasteboard`. **Neither needs Accessibility permission**, which avoids TCC/MDM trouble on the managed Mac. If ⌥Space is taken by another app, an alert says so and the panel opens from the menu bar instead. The panel also opens when the app is launched by hand (not when macOS starts it at login) and from the menu bar menu (dictionary icon), because on a full menu bar the icon can sit under the notch.

## Words-only rule (input boundary)
Only a single Japanese word may leave the Mac (`WordsOnlyRule`):
- Text longer than 30 characters, or containing a newline, `。` or `、`, is not a word ("Words only — edit down to the word."). Extraction ([ADR 0004](adr/0004-sentences-extracted-locally.md)) lists the words in such text instead, found locally.
- Text with no kana or kanji is rejected ("Japanese words only."). English → Japanese lookup is out of scope.

Claude receives only the Word and its dictionary entry (Reading, part of speech, senses). The i+1 example starts automatically only for words found in JMdict. Unknown words, which is where client names and internal codenames end up, are sent only when the user clicks "Ask AI". The panel footer says "AI on · only the word and its dictionary entry are sent" or "AI off · everything stays on this Mac".

## Word identity
- The note's **Word is the JMdict headword** found for the copied text: exact match, then a small rule-based de-inflector (`伺いました` → `伺う`, `書かれました` → `書く`), then the longest dictionary prefix followed only by hiragana (`検討させていただきます` → `検討`, `対応できません` → `対応`). する-verbs keep the noun headword (`検討`). The hiragana-only rule stops `ノートラス` from matching `ノート`. macOS `NLTagger` gives no Japanese lemmas (checked 2026-11-15), so this is done in code.
- **Reading** is the first JMdict reading that applies to that kanji form; homographs are separate entries the user picks from. Usually-kana words (ありがとう) show their kana form.
- A duplicate is **Word + Reading**. Same Word with a different Reading is a different note: the panel shows "Same word with another reading in Anki" but Add stays enabled.
- A card can be added even if the AI part fails (dictionary fields and the Tatoeba example).

## Example sentences
- **Default (AI off):** the first Tatoeba sentence attached to the chosen entry (`jmdict-examples-eng` from jmdict-simplified, built into the SQLite file by `scripts/build-dictionary.py`). The Word is bolded where it appears; for an inflected form the app bolds the longest matching prefix, or nothing. No Tatoeba sentence → no Example. Measured on the user's work-vocabulary deck: 67% of its words have one.
- **i+1 (AI on):** Claude writes one example where every word except the target is a Known word, plus the Hint (always requested, shown on the EN→JP card) and, in Japanese mode for a word without a local Japanese definition, a Japanese Meaning.
  - **Known words:** the word field of cards in decks whose Known words setting is "Started cards" (started cards only) or "All cards" (every card). By default, started decks use Started cards, and unstarted N5/N4 decks such as Ankidrone N5 and N4 use All cards. Built from AnkiConnect (`findCards "deck:…" -is:new` → `cardsInfo`/`notesInfo`), cached in `~/Library/Application Support/Kotonoha/known-words.json`, refreshed at most once a day or on demand. It holds only the user's study vocabulary, never work text.
  - Vocabulary only; grammar isn't checked.
  - The 4,814-word list is ~21k tokens, cached by Claude Code after the first call. List size barely matters; thinking does (see Status).
  - The model must wrap the Word as it appears in the sentence in exactly one `<b>…</b>`; a wrong bold is re-marked or rejected in code.

## Deck-aware duplicate check
- **Checked decks** are chosen in Settings. Default: every deck with at least one started card. Kotonoha's own deck is always checked, even when a saved choice predates it (renamed from `Japanese::Kotoba`), so a word is never added twice. Unstarted decks (Ankidrone N5, N4, N1) are excluded, so a word that exists only there can still be added.
- Within a checked deck, **every card counts**, including new ones.
- A match shows "Already in <deck>" and **blocks** Add.
- **Word field per note type** is auto-detected (a field named like `VocabKanji`, `Word`, `Expression`, `Vocab`), with an override in Settings. Both the duplicate check and the Known words use it.

## Settings
AI on/off · Checked decks · Known words per deck (Not used / Started cards / All cards) · Word field per note type. Later features add more (app language, explanation language, History, Kotonoha deck, Open at login, hide example translations).

## Library
A regular window (⌘L, or "Library…" in the menu bar menu). The ⌥Space panel stays capture-only.

- **Source:** every note of note type `Kotoba (JP⇄EN)`, read and written live through AnkiConnect; no local database (ADR 0001). Anki closed → "Can't reach Anki", list empty.
- **List:** Word, Reading, Meaning (the detail shows Added, card count and Directions). Search over Word / Reading / Meaning. Newest first. No learning stats.
- **Detail:** Meaning, EN→JP hint, Example and Translation are editable; the Example must keep exactly one `<b>…</b>`. Nothing is written to Anki until **Save**. "Open in Anki" (`guiBrowse`) for review history.
- **Card directions:** can be **added** (set `JPEN`/`ENJP` to `"y"` → Anki generates the card immediately). Not removed from the Library: emptying the field leaves the old card in place (Anki's Tools → Empty Cards cleans it up).
- **Delete:** one note at a time, after a confirmation ("Review history is lost. This can't be undone.").

## Note type `Kotoba (JP⇄EN)` (created or updated on launch)
Fields: `Word, Reading, Meaning, Hint, Usage, Scenarios, FormalityLevel, FormalityNote, Example, ExampleEN, JPEN, ENJP`

- The card uses only **Word, Reading, FormalityLevel, Meaning, Hint, Example, ExampleEN**. `Usage`, `Scenarios` and `FormalityNote` are left over from the first design and stay so existing notes don't need migrating; the templates are updated in place (`updateModelTemplates`, `updateModelStyling`).
- No furigana and no romaji anywhere.
- `FormalityLevel` is one of `Casual`, `Neutral`, `Polite`, `Humble`, `Respectful` (in Japanese explanation mode: `カジュアル`, `中立`, `丁寧`, `謙譲`, `尊敬`), shown as a colored badge; the CSS colors both spellings.
- `JPEN`/`ENJP` hold `"y"` or are empty, so Anki generates only the ticked cards. JP→EN is the default; EN→JP is opt-in, because without a Hint it is ambiguous for words that share a gloss (`承認`/`了承`/`許可` = "approval").
- Notes get the tag `kotobabar` (kept from the old app name).

### Card layout
Templates and CSS: [card-design/preview.html](card-design/preview.html) (open in a browser; light/dark toggle). `NoteType.swift` ships the same templates and CSS; `NoteTypeTests` fails if the two drift, so change both together.

| Card | Front | Back |
|---|---|---|
| JP→EN | Word only (large, centered) | Word, Reading · Formality badge · Meaning · Example (Word bold) · ▸ Show translation |
| EN→JP | Meaning + Hint | Meaning + Hint (small) · Word, Reading · Formality badge · Example · ▸ Show translation |

- **Reveals are tap-only** (desktop + AnkiMobile + AnkiDroid): native `<details>`/`<summary>`, no hover, no custom JavaScript.
- Style: centered, Hiragino Sans (Noto Sans CJK fallback on Android), Word ~48px, light + dark via Anki's `.nightMode` class.

## AnkiConnect calls (`AnkiClient`)
`version` (status) · `createDeck` · `modelNames` → `createModel` / `updateModelTemplates` / `updateModelStyling` · `deckNames` and started/new counts (Settings) · multi-deck `findNotes` (duplicate check) · `addNote` (tag `kotobabar`) · `findCards` → `cardsInfo` / `notesInfo` (Known words). On launch: ensure the deck and note type exist; if Anki is closed, the panel footer says "Anki isn't running, or AnkiConnect isn't installed (add-on 2055492159)." and Add is disabled.

Library: `findNotes "note:Kotoba (JP⇄EN)"` → `notesInfo` (Added = note ID, the creation time in ms) · `updateNoteFields` · `deleteNotes` · `guiBrowse "nid:<id>"`. `updateNoteFields` and `deleteNotes` return `"result": null`, which `AnkiClient.decode` accepts. AnkiConnect's URL can be overridden with the `AnkiConnectURL` default.

## Claude call (`ClaudeCodeClient`)
Runs the local Claude Code CLI headless with the user's own login: `claude -p … --system-prompt … --model … --effort … --tools "" --strict-mcp-config --setting-sources "" --no-session-persistence`, from the temp directory, so no CLAUDE.md, hooks, plugins or MCP servers load. Full explain passes the prompt as an argument with stdin closed (otherwise the CLI waits 3 s for stdin). Enrich passes no prompt argument: it adds `--input-format stream-json` and writes the Word and its entry to stdin as one user message, so a `claude` launched ahead and a fresh one are called the same way ([ADR 0009](adr/0009-faster-ai-example.md)). `claude` is found in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, then through the user's login shell (npm/nvm/volta installs). `claude auth status` drives the "not logged in" setup message.

| Call | When | Model / effort | Output |
|---|---|---|---|
| Enrich (i+1 example + Hint) | every JMdict word, AI on | `claude-haiku-5-5` / low | `stream-json`; labeled fields parsed as they arrive |
| Full explain | "Ask AI" for words not in JMdict | `claude-opus-5-5` / medium | `--json-schema` → `structured_output` |

While a panel is open, one Enrich `claude` is kept launched ahead (`ClaudePrewarmer`, ~200 MB idle). It waits on stdin, so nothing is sent until a Word is looked up, and the next i+1 call skips Claude Code's 0.25–0.5 s startup. A call uses it only if it is still running, under 10 minutes old, and was launched for the same `claude` executable and Known words; otherwise the call launches a new one. It is stopped when the last panel closes or AI is turned off ([ADR 0009](adr/0009-faster-ai-example.md)).

Putting the reply format and a filled-in sample in the user message (not the system prompt) fixed Haiku's format errors (8/8 correct); the parser also tolerates a missing `EXAMPLE:` label. Usage counts against each user's Claude plan.

## Architecture
The folder map, conventions and commands are in [AGENTS.md](../AGENTS.md#project-structure). In short: `Sources/Kotonoha/` is grouped by feature, one type per file, and `Tests/KotonohaTests/` mirrors it. `Resources/Info.plist` sets LSUIElement and NSAllowsLocalNetworking; `scripts/` holds install, bundle, test and e2e.
- No API key and no secrets anywhere.
- No App Sandbox (not distributed through the App Store), so outgoing network calls and running `claude` need no entitlements.
- The dictionary (108 MB, built in ~1.5 min from ~90 MB of downloads, including the Japanese definitions of [ADR 0008](adr/0008-japanese-mode-definitions.md)) lives in `~/Library/Application Support/Kotonoha/`, outside the repo. JMdict/JMnedict (CC BY-SA 4.0, EDRDG), Tatoeba (CC BY 2.0 FR) and Japanese Wiktionary (CC BY-SA 4.0) are credited in the README.

## Status (2026-11-17)
The MVP is built and verified by the unit suite (158 tests), live tests and `scripts/e2e.sh` (AI off, AI on, Japanese mode, Anki unreachable: all checks pass).

| Measured | Result |
|---|---|
| Dictionary result (AI off) | max 3 ms, median < 1 ms |
| Duplicate check across Checked decks | max ~200 ms, median ~60 ms |
| i+1 example (AI on, 4,814 Known words) | median 1.5–1.9 s; 32 of 33 under 3 s across three E2E runs; slowest ~4.5 s |
| i+1 after [ADR 0009](adr/0009-faster-ai-example.md) (2026-11-16, 4,716 Known words) | example median 1.3–1.4 s, Add enabled (done) median 1.5–1.6 s; 22 of 24 under 3 s across two E2E runs (AI on, Japanese); slowest 4.1 s. Benchmark, 100 calls: done 1.2 ± 0.5 s sooner than before |
| i+1 with Haiku 4.5 ([ADR 0009](adr/0009-faster-ai-example.md) step 4, benchmark session 2, 100 calls) | example 1.13 ± 0.05 s, done 1.35 ± 0.05 s (0.65 s and 0.63 s sooner than Haiku 5.5 in the same session); 100% under 3 s, slowest 2.6 s (Haiku 5.5: 11.4 s); plainer, sometimes wrong sentences. The app still uses Haiku 5.5; the model choice is open |
| Ask AI (word not in JMdict, Opus 5.5) | 5–11 s |
| JMdict coverage of the user's work-vocabulary deck | 97% of words; 67% have a Tatoeba example |

Why the i+1 tail exceeds 3 s: Haiku 5.5 sometimes decides to think (~500 tokens) before writing. Claude Code exposes no reliable way to switch that off; `alwaysThinkingEnabled: false` plus `MAX_THINKING_TOKENS=0` cut it from most calls but not all. While it waits, the example area shows progress with the elapsed seconds; the Tatoeba example appears only if the AI call fails. In the ADR 0009 benchmark Haiku 4.5 had no tail (slowest 2.6 s) but wrote plainer, sometimes wrong sentences; the model choice is still open.

Also found and fixed during testing: `.fullSizeContentView` on the self-sizing panel crashed the app with a layout loop; on a full menu bar the status item landed under the MacBook notch, so the app now starts the icon 260 pt from the right edge (undocumented `NSStatusItem Preferred Position <autosave name>` default; ⌘-dragging it overwrites that).

## Verification
1. `scripts/install.sh` → app in `~/Applications`, dictionary downloaded, panel opens; the footer lists any missing setup (dictionary, Claude Code or its login when AI is on, Anki/AnkiConnect)
2. Anki open → the `Japanese::Kotonoha` deck and the `Kotoba (JP⇄EN)` note type appear
3. Copy `稟議` → ⌥Space → dictionary fields at once, with the Tatoeba example (AI off) or progress until the i+1 example (AI on, ~3 s; Tatoeba if AI fails)
4. Add with both directions → Anki shows **1 note, 2 cards**; only JP→EN → 1 card
5. `稟議` again, or another entry and back → "Already in <deck>", Add blocked
6. Copy `approval` → "Japanese words only"; nothing is ever sent for a sentence
7. `検討させていただきます` → Word `検討`; `伺いました` → `伺う`
8. `生物` → two entries; after adding せいぶつ, なまもの shows the other-reading hint
9. `ノートラス` → "not in the dictionary", nothing sent until "Ask AI"; `佐藤` → shown as a surname
10. Quit Anki → footer shows the Anki problem, Add disabled
11. Library: list, search, edit, add a direction, delete
12. `scripts/test.sh` offline suite; `KOTONOHA_LIVE=1 scripts/test.sh --filter Live` for the real dictionary, Anki (read-only) and Claude Code

## Risks / unverified
- AnkiConnect installed 2026-11-15 and reachable; MDM did not block it, nor the locally signed app.
- `<details>` reveals on AnkiMobile/AnkiDroid not yet checked on a phone.
- ⌥Space may clash with another app's shortcut; it is hard-coded (an alert explains the clash).
- **Unconfirmed:** whether company policy allows a personal tool to use the company Claude seat this way.

## Out of scope (later)
Distribution beyond the source install (notarized app, in-app dictionary download, first-run setup window), online version, text over 300 characters, English → Japanese lookup, TTS audio, duplicate checks against Yomitan notes, a configurable hotkey. Library: learning stats, bulk delete, removing a card direction, undo, offline access.

# Kotonoha: guide for agents and contributors

macOS menu bar app: copied Japanese word → JMdict lookup (+ optional Claude i+1 example) → Anki note.
Plan: [docs/mvp-plan.md](docs/mvp-plan.md). Vocabulary: [GLOSSARY.md](GLOSSARY.md). Decisions: [docs/adr/](docs/adr/).
Card templates/CSS: [docs/card-design/preview.html](docs/card-design/preview.html). User docs: [README.md](README.md).

## Skills: read before writing Swift

Three skills are committed in `.claude/skills/`. Claude Code loads them automatically; other agents should open
the `SKILL.md` and only the reference files relevant to the change.

| Skill | Use when | Entry point |
|---|---|---|
| swiftui-pro | writing or reviewing views and `@Observable` models | `.claude/skills/swiftui-pro/SKILL.md` |
| swift-concurrency-pro | anything with `async`, `Task`, actors, `Process`, `URLSession` | `.claude/skills/swift-concurrency-pro/SKILL.md` |
| swift-testing-pro | writing or reviewing tests | `.claude/skills/swift-testing-pro/SKILL.md` |

The skills are generic; **this project overrides them** where they disagree:

- Deployment target is **macOS 14**, SDK **macOS 26**, Swift 6.3 (Command Line Tools). Ignore the skills' iOS 27 / Xcode 27 /
  Swift 6.4 targets and anything about iPad, iPhone Duo or UIKit. APIs newer than macOS 14 need `#available`;
  27-SDK APIs are unusable.
- Interface strings use `tr("…")` with a Japanese entry in `L10n.ja`, not String Catalogs.
- Keep `localizedCaseInsensitiveContains` for Japanese search: `localizedStandardContains` folds dakuten (か matches が).
- `Mutex` needs macOS 15: use `OSAllocatedUnfairLock`.
- GCD is fine for AppKit interop and the process timeout timer; everything else uses Swift concurrency.

## Toolchain and commands

Command Line Tools only, no Xcode. XCTest is unavailable; tests use Swift Testing (`import Testing`).

| Task | Command |
|---|---|
| Build | `swift build` |
| Test (unit) | `scripts/test.sh` (plain `swift test` can't find `Testing` with Command Line Tools) |
| One suite | `scripts/test.sh --filter PanelFlowTests` |
| Live (real dictionary, Anki read-only, Claude Code) | `KOTONOHA_LIVE=1 scripts/test.sh --filter Live` |
| AI latency benchmark (ADR 0009, real Claude Code, ~50 calls per run) | `KOTONOHA_BENCH=1 KOTONOHA_BENCH_LABEL=before [KOTONOHA_BENCH_ROUNDS=5] scripts/test.sh --filter AILatencyBenchmark` → `/tmp/kotonoha-bench/before.jsonl`; compare two runs with `python3 scripts/bench_compare.py /tmp/kotonoha-bench/before.jsonl /tmp/kotonoha-bench/after.jsonl [--words]` |
| End-to-end through real windows | `scripts/e2e.sh [off\|on\|ja\|ankidown\|all]` → snapshots in `/tmp/kotonoha-e2e/` (needs Anki; `on`/`ja` use Claude) |
| Format | `swift format -i -r Sources Tests` |
| App bundle | `scripts/bundle.sh` → `build/Kotonoha.app`, signed with the local "Kotonoha Local" identity (`scripts/signing-identity.sh`) |
| Install like a teammate | `scripts/install.sh` (dictionary: `scripts/build-dictionary.py`) |
| App icon | `swift scripts/make-icon.swift` → `Resources/AppIcon.icns` |

If every build shows a keychain prompt for codesign, run `scripts/signing-identity.sh --allow-codesign` once in Terminal.

## Project structure

Sources are grouped by feature; tests mirror the same folders.

```
Sources/Kotonoha/
  App/           AppDelegate (@main, status item, ⌥Space, windows), AppState (shared state), HotKey, LoginItem, LegacyMigration,
                 SingleInstance (newest launch quits older copies)
  Panel/         PanelModel (+ PanelModelStates), PanelView and its parts (PanelSearchField, WordResultView, ExampleCard, AddBar,
                 SentenceView, CandidateRow, SentenceTranslationView, PanelFooter, …), SearchTextView, KotonohaPanel
  Dictionary/    DictionaryStore (SQLite), DictionaryEntry, Definition (meanings in the Explanation language), WordLookup,
                 Deinflector, WordExtractor
  Explanation/   Explanation, ExplanationLanguage, FormalityLevel, BoldExample, ExplanationPrompt, Enrichment, ClaudeCodeClient,
                 ClaudePrewarmer (one `claude` launched ahead while a panel is open, ADR 0009), WordsOnlyRule
  Anki/          AnkiClient (AnkiConnect), AnkiDecks, DeckName, AnkiNote, NoteType, WordFields, KnownWordCleaner
  Library/ History/ Settings/   window models and views
  Translation/   SentenceTranslator (Apple Translation, on-device only)
  ScreenText/    Screen lookup (⌥⇧Space, ADR 0010): FrozenScreen, ScreenCapture (ScreenCaptureKit, display under the pointer),
                 SelectionOverlay/SelectionView (drag a box on the frozen screen), TextRecognizer (Vision, on-device),
                 ScreenLookup (capture → select → recognize → panel), ScreenLookupSteps (the screen steps, fakeable in tests)
  Localization/  L10n (tr, Japanese strings)
  Components/    reusable views: WordHeader, KeyHint, SourceTag, FormalityBadge, BoldExampleText
  Support/       ChildProcess (non-blocking, cancellable Process; can launch ahead and take stdin later), userMessage,
                 JapaneseCharacter, EmojiShortcode (removingEmojiShortcodes: strips Slack :emoji: codes)
  E2E/           scripted end-to-end mode (-E2EOutput), driven by scripts/e2e.sh; TextImage (rendered text standing in for
                 a screen capture)
Tests/KotonohaTests/
  <same feature folders>/   one suite per file, named after the suite
  Support/       TestSupport (makeStore, testSettings, testDefaults, eventually, repositoryRoot), Fixtures, FakeAnki,
                 FakeClaude (stand-in `claude` CLI)
  ScreenText/    pure helpers, the overlay view, OCR of rendered text and the lookup flow with fake capture and selection;
                 never ScreenCaptureKit (permission prompt)
  Live/          opt-in live suite (KOTONOHA_LIVE=1) and AI latency benchmark (KOTONOHA_BENCH=1)
```

## Code conventions

- **One type per file**, file named after the type. Extension-only files get a descriptive name **without `+`**
  (`PanelModelStates.swift`, `JapaneseCharacter.swift`).
- **Views** are small structs; split a `body` into child view structs, not computed `some View` properties, once it grows.
  Logic and side effects belong in the `@MainActor @Observable` model, not inline in `body`.
- **Concurrency** (Swift 6 language mode): models are `@MainActor`. After every `await`, assume state changed:
  check `Task.isCancelled` or that the panel still shows the same Word before writing results. Never report a
  `CancellationError` as a failure. No `@unchecked Sendable` without a lock that makes it true (and a comment saying so).
  Run external commands through `ChildProcess`, never blocking `waitUntilExit`/`readDataToEndOfFile` on a concurrency thread.
- **Errors shown to users** go through `userMessage(_:)`.
- **Glossary terms** in code and UI: Word, Reading, Explanation, Library, History, Extraction… (GLOSSARY.md).
- Comments only when the *why* isn't obvious from the code.

## Testing conventions

- Every feature: unit tests, plus a case in `Sources/Kotonoha/E2E/E2E.swift` and `scripts/e2e_check.py` if it shows in
  the panel, Library or Settings.
- Suites are structs. Use `try #require(...)` instead of `!` or `guard … else { return }` (a test that returns early passes
  silently). Prefer separate `#expect`s over `a && b`, and `== false` over `!` inside `#expect`.
- Parameterize near-identical cases with `@Test(arguments:)`.
- No fixed sleeps to prove something happened: use `eventually { … }`.
- Tests must never reach the user's Anki or preferences: use `testSettings()` / `testDefaults()` / `FakeAnki`.
- Gate tests on the environment with traits (`.enabled(if:)`), never with an early `return`.

## Product rules (don't break these)

- Performance: dictionary result < 1 s (measured ~1–3 ms); AI i+1 example ~< 3 s (median ~1.4 s since ADR 0009).
- Facts and default examples come from the local JMdict/Tatoeba file. AI is optional (off by default) and only writes the
  i+1 example and Hint (ADR 0002, 0003), plus, in Japanese mode, a Japanese Meaning for a Word Japanese Wiktionary
  lacks (ADR 0008), and, after an explicit Ask AI click, a full Explanation for a word not in JMdict.
  Claude access is the local Claude Code CLI; no API keys.
- **Words-only rule:** only the Word and its Dictionary entry are ever sent to Claude; unknown words only on an explicit click.
- Sentences are translated only on-device with Apple's Translation framework (ADR 0006): never AI or a web translator, never saved.
- Kotonoha's deck is a setting (default `Japanese::Kotonoha`). Never modify, move or delete other cards or decks: only
  Kotonoha's note type moves, and only decks Kotonoha created are deleted, when empty (ADR 0007).
- The app was renamed from KotobaBar. Keep the note type `Kotoba (JP⇄EN)`, the tag `kotobabar`, `LegacyMigration` and
  `moveLegacyDeck`: users' existing cards depend on them.
- No secrets in the repository (`.env`, `credentials*.json`, `token_*.json`, `*.pem` are ignored).

## Workflow

1. Branch from `main` (`feat/…`, `fix/…`, `refactor/…`, `test/…`).
2. Commit messages follow Conventional Commits (`feat(panel): …`, `fix(anki): …`), explaining why.
3. Before merging: `swift format -i -r Sources Tests`, `swift build` without warnings, `scripts/test.sh` green, and
   `scripts/e2e.sh` for anything visible in a window.
4. Record lasting decisions as an ADR in `docs/adr/` and new terms in GLOSSARY.md.

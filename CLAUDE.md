# Kotonoha

macOS menu bar app: copied Japanese word → JMdict lookup + Claude explanation → Anki note. Plan: [docs/mvp-plan.md](docs/mvp-plan.md). Vocabulary: [GLOSSARY.md](GLOSSARY.md). Decisions: [docs/adr/](docs/adr/). Card templates/CSS: [docs/card-design/preview.html](docs/card-design/preview.html).

## Toolchain
- Command Line Tools only, no Xcode. **macOS 26 SDK**: do not use APIs new in the 27 SDK, even though the `swiftui-whats-new-27` skill describes them.
- Tests use Swift Testing (`import Testing`); XCTest is not available with Command Line Tools.

## Commands
- Build: `swift build`
- Test: `scripts/test.sh` (plain `swift test` can't find the `Testing` module with Command Line Tools)
- Live test (real dictionary + Claude Code call): `KOTONOHA_LIVE=1 scripts/test.sh --filter Live`
- End-to-end (real app windows; AI off, AI on, Japanese mode, Anki down): `scripts/e2e.sh` → snapshots in `/tmp/kotonoha-e2e/`
- Install like a teammate: `scripts/install.sh` (dictionary: `scripts/build-dictionary.py`)
- Format: `swift format -i -r Sources Tests`
- App icon: `swift scripts/make-icon.swift` → `Resources/AppIcon.icns`
- App bundle: `scripts/bundle.sh` → `build/Kotonoha.app`, signed with the local "Kotonoha Local" identity (`scripts/signing-identity.sh`) so the signature (and anything macOS ties to it, like the login item) stays stable across rebuilds. If every build shows a keychain prompt for codesign, run `scripts/signing-identity.sh --allow-codesign` once in Terminal (asks for the login password)

## Rules
- For every feature: unit tests, plus a case in `E2E.swift` + `scripts/e2e_check.py` if it shows in the panel, Library or Settings.
- Performance targets: dictionary result < 1 s (measured ~1–3 ms); AI i+1 example ~< 3 s (measured median 1.8 s).
- Use the terms in GLOSSARY.md in code and UI (Word, Reading, Explanation, Library, History, Extraction…).
- Every interface string goes through `tr("…")` with a Japanese entry in `L10n.ja` (a test fails otherwise).
- Facts and default examples come from the local JMdict/Tatoeba file; AI is optional (off by default) and only writes the i+1 example and Hint (ADR 0002, 0003). Claude access is the local Claude Code CLI, no API keys.
- Only the Word and its Dictionary entry are ever sent to Claude (Words-only rule); unknown words only on an explicit click.
- The app was renamed from KotobaBar. Keep the note type `Kotoba (JP⇄EN)` and tag `kotobabar`: users' existing cards use them. Keep `LegacyMigration` and `moveLegacyDeck`.
- Kotonoha's deck is a setting (default `Japanese::Kotonoha`). Never modify, move or delete other cards or decks: only Kotonoha's note type moves, and only decks Kotonoha created are deleted, when empty (ADR 0007). Tests must not reach the user's Anki: use `testSettings()` / `FakeAnki`.
- Sentences are translated only on-device with Apple's Translation framework (`SentenceTranslator`, ADR 0006): never AI or a web translator, never saved.

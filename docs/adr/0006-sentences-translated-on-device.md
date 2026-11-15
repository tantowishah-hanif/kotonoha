# Sentences are translated on the Mac only (Apple Translation)

A copied sentence (or a phrase that isn't one dictionary word) now also shows an English translation above its word list. The translation comes only from Apple's Translation framework through `TranslationSession(installedSource:target:)` (macOS 26). That initializer only uses language packs already installed on the Mac, so the sentence is translated on-device. Claude, web translators and any other service are never used for sentences. Work sentences may contain client or project details, and the original privacy boundary (ADR 0004) stays: the sentence is never sent anywhere and never saved, and the translation isn't saved or cached either.

## Consequences

- Japanese and English must be downloaded once in System Settings → General → Language & Region → Translation Languages. Until then the panel shows a Download button that opens that pane and re-checks every 2 s, then translates. Only the language model is downloaded; no text is sent.
- The in-app download sheet (`prepareTranslation()` via SwiftUI's `.translationTask`) isn't used. Whether it shows correctly from a non-activating floating panel wasn't verified, and System Settings works the same everywhere.
- On macOS before 26 the panel says translation isn't available; Extraction still works.
- "Hide example translations" also hides the sentence translation behind "Show translation" (⌘T).
- That the framework runs fully offline comes from Apple's documentation. It is checked by hand with Wi-Fi off once the pack is installed.
- Translation quality is the framework's. It's meant as a reading aid next to the word list, not as card content; sentences still never go to Anki.

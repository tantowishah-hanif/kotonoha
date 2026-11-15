# Sentences are split into words on the Mac, never sent

A copied sentence used to be blocked by the Words-only rule. Now it opens a list of the dictionary words in it, found on this Mac (macOS word segmentation plus JMdict lookups and the de-inflector). The sentence itself is never sent to Claude and never saved, and neither History nor the Known-words cache records words opened from it. The user opens words one at a time (↗, Return or "Open in panel"). Each opens its own panel and, with AI on, its own Claude call, which sends only that word and its dictionary entry, exactly as for a copied word.

This keeps the original privacy boundary (work sentences stay on the machine) while giving back the "text → words" step of the user's old pipeline, which used to need an AI.

## Consequences

- Extraction quality depends on macOS tokenization and a stop list (particles, auxiliaries, する/こと…, lone kanji). Measured on work sentences: 3–16 ms, clean word lists. Some grammar words may still slip through; they're simply not opened.
- Each word is tagged New, Known, in a Checked deck, or not in the dictionary. (Until 2026-11-15 the list had checkboxes with new words preselected and "Open N" for up to 5 at once; the Word preview made reading in place the main use, so they were removed.)
- Text over 300 characters isn't extracted; the panel says it's too long. Chat emoji codes that Slack copies as text (`:big_kansha:`) are removed from copied text first, so they don't count.
- A katakana run that JMdict doesn't have as a whole (デモテナント, ログラス) is listed whole as "Not in dictionary", never split into the dictionary words inside it (デモ+テナント, ログ+ラス), because a dictionary can't tell a compound from a name. Opening it shows "not found", and it reaches Claude only through "Ask AI anyway".
- A short phrase that isn't one dictionary word follows the same rule (2026-11-15): if its words are joined by hiragana it is a sentence and is never sent to AI whole, even with "Ask AI"; only a single word (or a kanji/katakana compound) can be asked about.
- Clicking or highlighting a word shows it in the Word preview under the list (2026-11-15; hover at first, changed to click so the preview only changes on purpose): the Dictionary entry and Tatoeba example, from the local file only. It never calls Claude, even with AI on, and records nothing in History; opening a panel (↗, Return or "Open in panel") is still the only way a word reaches Claude.
- The sentence is also translated on the Mac, never by AI (2026-11-15, [ADR 0006](0006-sentences-translated-on-device.md)).

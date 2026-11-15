# Japanese explanation mode: Japanese definitions from Japanese Wiktionary

Settings → Explanation language → Japanese (日本語で説明) lets the user learn Japanese through Japanese. JMdict has only English (and other European) glosses. The Japanese–Japanese dictionaries people use most (大辞林, 大辞泉, 広辞苑, 明鏡) are commercial and can't be bundled. Japanese Wiktionary can: 128,379 Japanese words with Japanese definitions, CC BY-SA 4.0 and GFDL (the same share-alike terms as JMdict), extracted weekly by kaikki.org (wiktextract).

`scripts/build-dictionary.py` downloads the extraction (~65 MB), matches it to JMdict entries by spelling and reading, and stores the senses in a `definitions` table keyed by entry and language code (`ja`). In Japanese mode the Meaning comes from there instantly. Claude writes only the i+1 example and the Hint, so the only wait is for the example, as in English mode. This keeps ADR 0002 (facts from a local dictionary) for Japanese too.

First version (2026-11-15, before this decision): Claude wrote every Japanese Meaning, which put a definition, an English translation and the example into each call.

## Consequences

- Coverage, measured on the user's data: 93% of the words in the user's Anki decks that are in JMdict, and 88% of JMdict's common entries (33% of all JMdict entries, most of which are rare). Matching follows "…の漢字表記" pointers and indexes the kanji spellings that kana headwords list (しめきる → 締め切る), and drops senses marked for another reading (工数: こうすう, not くすう).
- Words without a Japanese definition (アサイン, リマインド): with AI on, Claude writes one (only these words wait for it); with AI off, the English gloss is shown with a note that it is English.
- Japanese mode no longer needs AI.
- The panel is all Japanese in this mode: the Meaning, and the example without its translation (Tatoeba's or the AI example's). The card's politeness badge is stored in Japanese (謙譲, 丁寧…); the card CSS colors both spellings. The app's interface still follows the separate App language setting.
- The Anki card keeps the example's English translation, behind "Show translation" so it isn't visible at first, and the Hint is English, because it sits on the EN→JP card's English side (decided 2026-11-15, after a first version that dropped both). The AI reply therefore has the same EXAMPLE / TRANSLATION / HINT lines in both languages; the example appears as soon as its line ends, so the translation adds no wait.
- Wiktionary's sense order isn't a learner's: some words list the general sense before the business one (対応 starts with 「二つある同種のものが互いに向かい合い…」). The panel and card show the first two senses.
- The dictionary file grows from 93 MB to 108 MB, and building it takes about 1.5 minutes instead of 20 s. A file built before this change has no `definitions` table: the footer asks to run `scripts/install.sh --update-dictionary`.
- Another language needs a `definitionCode` on `ExplanationLanguage` and rows in `definitions` with that code. JMdict's own glosses in German, French, Russian and others would be the obvious source.

# Japanese explanation mode: AI writes the Meaning

Settings → Explanation language → Japanese (日本語で説明) lets the user learn Japanese through Japanese. JMdict has only English (and other European) glosses, and no freely licensed Japanese–Japanese dictionary of comparable quality exists: 大辞林 and 広辞苑 are commercial, and Japanese Wiktionary is patchy. So in this mode Claude writes the Meaning as a short Japanese definition (15–40 characters) and the Hint in Japanese. This is a deliberate exception to ADR 0002 for the Meaning field only.

## Consequences

- The mode needs AI. With AI off, the Meaning stays the JMdict English gloss.
- Word, Reading, part of speech and Formality level still come from JMdict, and the English gloss stays visible as a secondary line, so the AI definition can be checked against it.
- Only the Word and its dictionary entry are sent, as in English mode (Words-only rule).
- Example translations stay in English.
- The explanation language is separate from the app language: one sets what Claude writes, the other sets the UI.

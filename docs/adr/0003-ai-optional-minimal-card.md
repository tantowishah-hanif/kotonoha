# AI is optional, the card is minimal, examples come from Tatoeba

Kotonoha works fully without AI. By default the card has Word, Reading, Formality level, Meaning (JMdict) and an Example taken from Tatoeba's sentence pairs, so the panel appears instantly and nothing is sent to Claude. Turning AI on replaces the Tatoeba example with an i+1 example built from the user's Known words in Anki, and adds a Hint for EN→JP cards. (Since 2026-11-15, with AI on the example area shows progress until the i+1 example arrives, and the Tatoeba example only if the call fails, instead of showing Tatoeba first and swapping.)

The goal was speed. Even with only the explanation fields written by AI, the panel took 3–5 s and the extra fields (Usage, Scenarios, Formality note) made the card heavier than needed for review.

## Considered Options

- **Keep AI enrichment for every word** (ADR 0002 as built): 3–5 s per word, and five AI fields per card.
- **Examples from the user's own Anki decks:** those decks mostly contain words the user already has, which are the words Kotonoha won't add.
- **AI always on for examples only:** still slow, and it requires Claude Code for basic use.

## Consequences

- Words with no Tatoeba sentence get no Example unless AI is on. Coverage for business vocabulary hasn't been measured yet.
- EN→JP cards are opt-in, because without an AI Hint they can be ambiguous.
- The i+1 call sends the Known-word list (about 3,500 words for this user) with each request. It is slower than plain enrichment. The list goes in a sorted, fixed system prompt so Claude caches it; a random 1,000-word subset saved only ~0.1 s, so the full list is kept (both measured in ADR 0009).
- The note type keeps its old unused fields; only its templates change.
- ADR 0002 still holds for facts (JMdict first). This ADR narrows what AI does.

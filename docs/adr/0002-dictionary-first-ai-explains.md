---
status: accepted; what AI writes is narrowed by ADR-0003; ADR-0008 adds Japanese definitions from Japanese Wiktionary (AI writes one only for words it lacks)
---

# Dictionary first, AI explains

Word, Reading, Meaning, part of speech and Formality level come from a local JMdict lookup. Claude, through each user's own Claude Code login, only writes the Hint, Usage, Scenarios, Example and Formality note for that dictionary entry. Asking Claude for everything took 10–13 s per word, and its facts couldn't be checked. The dictionary answers in under 0.1 s with vetted readings and senses. The remaining AI step takes about 3–5 s on a small model (Haiku 5.5), because it only writes prose around known facts.

## Considered Options

- **AI for everything** (the first version): slow, and Reading and Meaning were unverified.
- **Online dictionaries (Jisho, Weblio, goo):** no official API, or terms that forbid scraping, and they would send each word to another service.
- **Claude API with keys:** dropped because everyone on the team already has Claude Code. Running it headless needs no keys and no separate billing.

## Consequences

- Kotonoha depends on a 93 MB dictionary file that `scripts/install.sh` downloads. JMdict and JMnedict are CC BY-SA 4.0 (EDRDG) and must stay credited.
- Words missing from JMdict (company jargon, new loanwords, names) get no automatic explanation. "Ask AI" (or "Ask AI about 「…」" for a phrase in a sentence) falls back to the full-AI path. It never runs on its own, so unknown words, which is where client and project names end up, aren't sent without a click.
- The Word is the JMdict headword (`検討`, not `検討する`), found by exact match, a small de-inflector, and a dictionary-prefix-plus-hiragana rule.

# Kotonoha

A personal tool that turns a single copied Japanese word into a business-Japanese explanation and an Anki note.

## Input

**Copied text**:
Whatever the user copied, or Screen lookup recognized on screen, and brought into the panel, before it becomes a Word. Both are handled the same way.
_Avoid_: Input word, query, OCR text

**Screen lookup**:
Reading text that can't be copied (a meeting, a shared screen, a video) from a frozen picture of the screen: the user drags a box around it, and the text recognized on this Mac becomes Copied text. The picture is kept only in memory, never saved or sent.
_Avoid_: OCR, screenshot, screen capture (as a feature name)

**Word**:
The JMdict headword a note is about, found from the Copied text (`検討させていただきます` → `検討`). Identified together with its Reading.
_Avoid_: Kotoba, term, vocab

**Dictionary entry**:
One JMdict entry: its kanji forms, Readings, senses and politeness tags. The source of the Word, Reading, Meaning and Formality level.
_Avoid_: Definition, result

**Extraction**:
Finding the dictionary words in a copied sentence, on this Mac. The sentence is never sent to Claude or saved; the user reads its words in the Word preview and opens any of them as a panel.
_Avoid_: Parsing, mining, tokenizing

**Word preview**:
The area under an extracted sentence's word list that shows the clicked or keyboard-highlighted word's Dictionary entry (Reading, meanings, Formality level, Tatoeba example), so it can be read without opening a panel. Local only: nothing is sent or saved.
_Avoid_: Tooltip, popover, hover card

**Sentence translation**:
The English translation of an extracted sentence, made on this Mac by Apple's Translation framework (never AI, never a web service, never saved). Shown above the word list.
_Avoid_: AI translation, machine translation (as a feature name)

**Words-only rule**:
The rule that only single Japanese words are looked up and sent to Claude (only the Word and its Dictionary entry); a sentence, or a phrase of words joined by hiragana, goes to Extraction instead and is never sent whole.
_Avoid_: Filter, sanitizer

## Explanation

**Explanation**:
The fields shown for a Word before it is added to Anki: facts from the Dictionary entry, an Example, and Claude's Enrichment when AI is on. For a Word not in the dictionary, Claude writes the whole Explanation, only after the user clicks "Ask AI" (AI on).
_Avoid_: Result, definition, response

**Known word**:
A word the user already studies in Anki: the word field of a started card in a deck whose Known words mode is "Started cards", or of any card in a deck set to "All cards" (Settings → Decks).
_Avoid_: Learned word, vocabulary list

**i+1 example**:
An Example that Claude writes using only Known words plus the target Word, so the target is the one new thing in the sentence.
_Avoid_: Personalized example, comprehensible input

**Checked deck**:
An Anki deck searched for duplicates before adding. Every card in it counts, reviewed or not. Kotonoha's own deck is always one.
_Avoid_: Duplicate deck, excluded deck

**Enrichment**:
The part of an Explanation that Claude writes for a Dictionary entry when AI is on: the i+1 example and the Hint (shown in the panel only when EN→JP is ticked), plus, in the Japanese Explanation language, the Meaning for a word Japanese Wiktionary lacks.
_Avoid_: AI result, generation

**Reading**:
The kana pronunciation of the Word. Two Words with the same spelling and different Readings are different notes.
_Avoid_: Yomikata, furigana, kana

**Meaning**:
What the Word means: the English gloss from the Dictionary entry's top senses, or, in the Japanese Explanation language, its Japanese definition from Japanese Wiktionary. For a word Wiktionary lacks, Claude writes one when AI is on; otherwise, or until Claude's arrives, the English gloss is used, with a note in the panel that it is English.
_Avoid_: Translation, definition

**Explanation language**:
The language of the Meaning, Hint and examples: English, or Japanese (Japanese definitions; the panel shows examples without translation, while the card keeps the English translation hidden and an English Hint). Separate from the app's interface language.
_Avoid_: Locale, UI language

**Hint**:
A few words shown next to the Meaning on an EN→JP card so it points to exactly one Word ("formal, from a superior").
_Avoid_: Clue, note

**Formality level**:
Where the Word sits on the politeness scale: Casual, Neutral, Polite, Humble (謙譲語) or Respectful (尊敬語).
_Avoid_: Register, keigo level

**Example**:
One Japanese sentence using the Word (shown in bold, in whatever form the sentence uses), paired with its English translation. From Tatoeba, an i+1 example when AI is on, or, for a Word not in the dictionary, part of the Explanation Claude writes on "Ask AI".
_Avoid_: Sample sentence

## Records

**History**:
The Words the user has looked up (not those opened from an extracted sentence), with their finished Explanation, kept on the Mac so a repeat lookup needs no Claude call. Turned off with "Keep history" in Settings. Not the same as the Library.
_Avoid_: Cache, recent words, log

## Anki

**Library**:
The collection of all Words the user has in Anki under Kotonoha's note type, and the window where they are searched, viewed, edited and deleted.
_Avoid_: Dashboard, word list, history

**Kotonoha deck**:
The Anki deck new cards go to (default `Japanese::Kotonoha`, set in Settings). Changing it moves Kotonoha's own cards there; other decks are never changed.
_Avoid_: Target deck, output deck

**Card direction**:
Which side a card tests: **JP→EN** shows the Word and asks for the Meaning; **EN→JP** shows the Meaning and asks for the Word. A note has one or both.
_Avoid_: Card type, reverse card

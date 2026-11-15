# Kotonoha

A macOS menu bar app for learning work Japanese. Copy a word anywhere, press **⌥Space**, and Kotonoha shows the dictionary entry and an example sentence instantly. One click adds a minimal Anki card.

- **Instant and offline by default.** Word, Reading, Meaning and politeness level come from JMdict, and the example sentence from Tatoeba, all stored on your Mac. Measured: under 3 ms per lookup.
- **Optional AI (off by default).** Turn it on in Settings and Claude, through your own Claude Code login, writes an **i+1 example** using only words you already study in Anki, plus a hint for EN→JP cards. Measured: about 1.5–2 s per example (median 1.8 s; occasionally around 4 s). You don't need an API key.
- **No duplicates.** Before adding, Kotonoha checks the Anki decks you choose, new cards included.
- **Sentences too.** Copy a sentence and Kotonoha lists its words (found on your Mac; the sentence is never sent or saved). Words you already know or have in Anki are unticked; open up to 5 at once.
- **History.** Every word you look up is kept on your Mac, so reopening one is instant with no Claude call (switch off in Settings).
- **English or Japanese.** The interface follows your Mac's language, and with AI on, explanations can be in Japanese (日本語で説明).
- **Only the word leaves your Mac, and only with AI on.** Sentences are blocked before anything is looked up. Claude receives only the Word and its dictionary entry. Words that aren't in the dictionary, such as client or project names, are never sent without a click.

## Requirements

- macOS 14 or later, with Command Line Tools (`xcode-select --install`). Xcode is not needed.
- For AI only: [Claude Code](https://claude.com/claude-code), logged in. Run `claude` once.
- [Anki](https://apps.ankiweb.net) with the AnkiConnect add-on: Tools → Add-ons → Get Add-ons → `2055492159`, then restart Anki.
- For sentence translation only: macOS 26, with Japanese and English downloaded once in System Settings → General → Language & Region → Translation Languages. Translation runs on the Mac; sentences are never sent to AI.

## Install

```sh
git clone <this repo> && cd Kotonoha
scripts/install.sh
```

The script creates a local code-signing certificate ("Kotonoha Local", in your login keychain, once, so permissions survive updates), builds the app into `~/Applications`, downloads the dictionary once (about 30 MB, around 1 minute), and starts Kotonoha. The panel opens at launch, and its footer lists anything still missing.

- **Update:** `git pull && scripts/install.sh`
- **Refresh the dictionary:** `scripts/install.sh --update-dictionary`

## Use

1. Select a Japanese word in any app and press ⌘C.
2. Press **⌥Space**. The panel shows the dictionary result and an example right away. You can also type or paste in the panel's search field: it looks up as you type, grows to 3 lines for long sentences (then scrolls), and Shift-Return adds a line break. With AI on, an i+1 example replaces it within a couple of seconds; the tag says which one you're seeing.
3. If the word has several entries (`生物`: せいぶつ / なまもの), pick the one you mean.
4. Choose **JP→EN** (default) and/or **EN→JP**, then click **Add to Anki** (⌘Return). Esc closes the panel.
5. A sentence or phrase shows its English translation (made on this Mac) and the dictionary words in it; tick up to 5 and press ⌘Return to open them.
6. Kotonoha opens at login (turned on at first launch; switch it off in Settings → General → Open at login). At login it stays in the menu bar without opening a panel.
7. Each new word opens a new panel on top of the last one, so earlier explanations stay readable (up to 5; the same word brings its panel back). "Close All Panels" is in the menu bar menu (dictionary icon).

| Shortcut | Action |
|---|---|
| ⌥Space | Open the panel with the copied word (works even when the dictionary icon is hidden under the notch) |
| ⌘Return | Add to Anki |
| ⌘Y | History: every word you looked up; reopen, delete, clear |
| ⌘L | Library: search, edit, add the EN→JP card, delete |
| ⌘, | Settings: app language, hide example translations (⌘T reveals), AI on/off, explanation language, history, which decks to check for duplicates, which count as known words, the word field per note type |

Cards go to the `Japanese::Kotonoha` deck with the `Kotoba (JP⇄EN)` note type, which Kotonoha creates (or updates) on launch. To use another deck, open Settings → Kotonoha deck, pick a group and a name, and click Move: Kotonoha's own cards move there (with their review history); other cards and decks are never changed, and the old deck is removed only if Kotonoha created it and it's left empty. The card shows Word, Reading, politeness level, Meaning, and the Example with its translation behind "Show translation". If AnkiConnect uses a port other than 8765, run `defaults write dev.kotonoha.Kotonoha AnkiConnectURL http://127.0.0.1:<port>`.

## Development

- `scripts/test.sh`: unit tests (fixture dictionary, no network).
- `KOTONOHA_LIVE=1 scripts/test.sh --filter Live`: real dictionary, real Anki (read-only), real Claude Code, with timings.
- `scripts/e2e.sh`: end-to-end run through the real app windows with AI off, AI on, Japanese mode, and Anki unreachable. It uses a throwaway `Kotonoha E2E` deck that is deleted afterwards, checks every result, prints timings, and writes window snapshots to `/tmp/kotonoha-e2e/`.

## Data and licenses

- Example sentences: [Tatoeba](https://tatoeba.org), CC BY 2.0 FR, attached to JMdict entries by jmdict-simplified.
- Dictionary: [JMdict](https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project) and JMnedict by the Electronic Dictionary Research and Development Group, used under [CC BY-SA 4.0](https://www.edrdg.org/edrdg/licence.html). The JSON conversion is by [jmdict-simplified](https://github.com/scriptin/jmdict-simplified). The dictionary file is downloaded to `~/Library/Application Support/Kotonoha/` and is not part of this repository.
- With AI on, i+1 examples are generated by Claude through your local Claude Code (Haiku 5.5). They count against your Claude plan's usage. Your Known-word list is read from Anki and cached in `~/Library/Application Support/Kotonoha/known-words.json`.

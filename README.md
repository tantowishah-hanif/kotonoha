# Kotonoha

![Copy a word, press ⌥Space: the dictionary entry appears at once, AI writes an i+1 example, and one click adds the card to Anki](docs/media/kotonoha-demo.gif)

A macOS menu bar app for learning work Japanese. Copy a word anywhere, press **⌥Space**, and Kotonoha shows the dictionary entry and an example sentence instantly. One click adds a minimal Anki card.

- **Instant and offline by default.** Word, Reading, Meaning and politeness level come from JMdict, and the example sentence from Tatoeba, all stored on your Mac. Measured: under 3 ms per lookup.
- **Optional AI (off by default).** Turn it on in Settings and Claude, through your own Claude Code login, writes an **i+1 example** using only words you already study in Anki, plus a hint for EN→JP cards. Measured: about 1–2 s per example (median 1.4 s; occasionally around 4 s). You don't need an API key.
- **No duplicates.** Before adding, Kotonoha checks the Anki decks you choose, new cards included.
- **Sentences too.** Copy a sentence and Kotonoha lists its words (found on your Mac; the sentence is never sent or saved). Click a word to read its meaning and example right there; each word is tagged New, Known, already in Anki, or Not in dictionary (katakana words JMdict doesn't have, such as デモテナント; these reach Claude only if you click Ask AI). Sentences over 300 characters aren't listed; copy a shorter part.
- **Text you can't copy.** Press **⌥⇧Space** to freeze the screen under the pointer, then drag a box around Japanese text in a meeting, a shared screen or a video. Kotonoha reads it on your Mac and looks it up as if you had copied it. Horizontal text only.
- **History.** Every word you look up is kept on your Mac, so reopening one is instant with no Claude call (switch off in Settings).
- **English or Japanese.** The interface follows your Mac's language, and explanations can be in Japanese (日本語で説明): Japanese definitions from Japanese Wiktionary on your Mac, with or without AI.
- **Only the word leaves your Mac, and only with AI on.** Sentences never reach Claude: they are split into words on your Mac. Claude receives only the Word and its dictionary entry. Words that aren't in the dictionary, such as client or project names, are never sent without a click. Screen lookup's screenshot stays in memory, is read on your Mac, and is never saved or sent.

## Installation

You need macOS 14 or later. Setup takes about 10 minutes. Steps 1–3 are required. Step 4 is only needed for AI examples, step 5 only for sentence translation, and step 6 only for Screen lookup.

### 1. Install Command Line Tools

Open **Terminal** (Applications → Utilities → Terminal) and run:

```sh
xcode-select --install
```

Click **Install** in the window that appears and wait for it to finish. Xcode is not needed. If you see "already installed", go to the next step.

### 2. Install Kotonoha

In Terminal:

```sh
git clone <this repo> && cd Kotonoha
scripts/install.sh
```

The script:

- creates a local code-signing certificate ("Kotonoha Local", in your login keychain, once, so permissions survive updates)
- builds the app into `~/Applications`
- downloads the dictionary once (about 90 MB, around 2 minutes, including Japanese definitions)
- starts Kotonoha

When it finishes, it lists anything that is still missing. The panel's footer shows the same list in orange.

### 3. Connect Anki

Kotonoha adds cards through **AnkiConnect**, a free Anki add-on. Without it, lookups still work, but you can't add cards.

1. Download and install [Anki](https://apps.ankiweb.net), then open it. If it asks, create a profile (any name).
2. In Anki's menu bar, choose **Tools → Add-ons**.
3. Click **Get Add-ons…**, paste this code, and click **OK**:

   ```
   2055492159
   ```

4. Quit Anki (⌘Q) and open it again. Add-ons only start after a restart.
5. Open Settings (⌘,), or copy a Japanese word such as `会議` and press **⌥Space**: Kotonoha checks Anki again then. If the orange "Anki isn't running…" line is gone from the footer, Anki is connected.

**Keep Anki open whenever you add cards.** Kotonoha talks to Anki only while Anki is running. On first connection, Kotonoha creates the `Japanese::Kotonoha` deck and the `Kotoba (JP⇄EN)` note type. It never changes your other decks or cards.

Still seeing the warning?

- Check that **AnkiConnect** appears in Tools → Add-ons and is enabled, then restart Anki.
- Check that AnkiConnect answers. In Terminal, run:

  ```sh
  curl -s 127.0.0.1:8765 -d '{"action":"version","version":6}'
  ```

  If it prints a version number, AnkiConnect is running.
- If you changed AnkiConnect's port, run `defaults write dev.kotonoha.Kotonoha AnkiConnectURL http://127.0.0.1:<port>`.

### 4. Optional: set up Claude Code for AI examples

AI is **off by default**, and Kotonoha works fully without it. With AI on, Claude writes an i+1 example sentence using words you already study, plus a hint for EN→JP cards. Kotonoha uses the [Claude Code](https://claude.com/claude-code) command-line tool with your own Claude login. No API key is needed. Usage counts against your Claude plan, so you need a paid plan (Pro or Max) or an Anthropic Console account.

1. Install Claude Code in Terminal:

   ```sh
   curl -fsSL https://claude.ai/install.sh | bash
   ```

   Other install methods are in the [Claude Code docs](https://docs.claude.com/en/docs/claude-code/setup).
2. Run `claude` once and log in when your browser opens. Then type `/exit`.
3. Turn AI on in Kotonoha (see [Turn on AI](#turn-on-ai) under Usage).

Kotonoha finds `claude` on its own, including installs through npm, nvm or Homebrew. If the footer says "Claude Code not found", repeat steps 1–2; if it says "isn't logged in", repeat step 2. Then make Kotonoha check again: in Settings (⌘,) turn **Use AI for i+1 examples** off and on, or quit Kotonoha from the menu bar and open it again.

With AI on, Kotonoha starts one `claude` process ahead of time while any panel is open, so the example appears sooner. It waits idle (about 200 MB of memory) and gets a Word only when an example is requested. It stops when the last panel closes or AI is turned off.

### 5. Optional: sentence translation

Sentence translation needs macOS 26. Download Japanese and English once in **System Settings → General → Language & Region → Translation Languages**. Translation runs on your Mac, and sentences are never sent to AI.

### 6. Optional: Screen lookup

Screen lookup (⌥⇧Space) reads text you can't copy, such as words in a meeting or a video. It needs macOS's Screen Recording permission:

1. Open **System Settings → Privacy & Security → Screen & System Audio Recording** (on macOS 14: **Screen Recording**). Pressing ⌥⇧Space the first time also asks.
2. Turn on **Kotonoha**.
3. Quit Kotonoha from the menu bar and open it again. macOS applies the permission only after a restart.

The screenshot stays in memory and the text is read on your Mac. Nothing is saved or sent. The permission survives updates because the app is always signed with your "Kotonoha Local" certificate.

### Updating

- **Update the app:** `git pull && scripts/install.sh`
- **Refresh the dictionary:** `scripts/install.sh --update-dictionary`

## Usage

### Your first card

1. Open Anki (keep it running in the background).
2. Select a Japanese word in any app, for example `会議`, and press **⌘C**.
3. Press **⌥Space**. The panel shows the Reading, Meaning, politeness level and an example sentence.
4. Leave **JP→EN** ticked and press **⌘Return** (or click **Add to Anki**).
5. In Anki, open the `Japanese::Kotonoha` deck. Your card is there.

### Turn on AI

Press **⌘,** to open Settings, go to the **AI** section and turn on **Use AI for i+1 examples**. When "AI is ready." appears, the next word you look up gets an AI i+1 example within a couple of seconds. A tag on the example shows whether you're seeing the dictionary example or the AI one. To get explanations in Japanese, set **Explanation language** to **Japanese (日本語で説明)**. This works with AI off too: definitions come from Japanese Wiktionary on your Mac, the panel shows examples without a translation (the Anki card keeps it behind "Show translation"), and the EN→JP hint stays in English. If you installed Kotonoha before Japanese definitions existed, run `scripts/install.sh --update-dictionary` once.

### Everyday use

1. Select a Japanese word in any app and press ⌘C.
2. Press **⌥Space**. The panel shows the dictionary result right away, with an example sentence (with AI on, see below). You can also type or paste in the panel's search field: it looks up as you type, grows to 3 lines for long sentences (then scrolls), and Shift-Return adds a line break. With AI on, the example area shows progress until the i+1 example arrives (usually within a few seconds); if AI fails, the dictionary example is shown instead. The tag says which one you're seeing, and **Regenerate** asks for a new one.
3. If the word has several entries (`生物`: せいぶつ / なまもの), pick the one you mean.
4. Choose **JP→EN** (default) and/or **EN→JP**, then click **Add to Anki** (⌘Return). Esc closes the panel.
5. A sentence or phrase shows its English translation (made on this Mac) and the words in it (katakana words that aren't in the dictionary are tagged Not in dictionary). Click a word to read its meanings and example in the Word preview below the list, without opening anything (or press Tab, then ↑/↓). To open a word in its own panel (to add it to Anki), click its ↗ or **Open in panel**, or press Return.
6. Kotonoha opens at login (turned on at first launch; switch it off in Settings → General → Open at login). At login it stays in the menu bar without opening a panel.
7. Each new word opens a new panel on top of the last one, so earlier explanations stay readable (up to 5; the same word brings its panel back). "Close All Panels" is in the menu bar menu (dictionary icon).

| Shortcut | Action |
|---|---|
| ⌥Space | Open the panel with the copied word (works even when the dictionary icon is hidden under the notch) |
| ⌥⇧Space | Screen lookup: freeze the display under the pointer and drag a box around text to look it up (Esc or right-click cancels; needs step 6) |
| ⌘Return | Add to Anki |
| ⌘Y | History: every word you looked up; reopen, delete, clear (also in the menu bar menu) |
| ⌘L | Library: search, edit, add the EN→JP card, delete (also in the menu bar menu) |
| ⌘, | Settings: app language, open at login, hide example translations (⌘T reveals), AI on/off, explanation language, Known-word refresh, history, Kotonoha deck, which decks to check for duplicates, which count as known words, the word field per note type |

Cards go to the `Japanese::Kotonoha` deck with the `Kotoba (JP⇄EN)` note type, which Kotonoha creates (or updates) on launch. To use another deck, open Settings → Kotonoha deck, pick a group and a name, and click Move: Kotonoha's own cards move there (with their review history); other cards and decks are never changed, and the old deck is removed only if Kotonoha created it and it's left empty. The card shows Word, Reading, politeness level, Meaning, and the Example with its translation behind "Show translation".

## Development

- `scripts/test.sh`: unit tests (fixture dictionary, no network).
- `KOTONOHA_LIVE=1 scripts/test.sh --filter Live`: real dictionary, real Anki (read-only), real Claude Code, with timings.
- `scripts/e2e.sh`: end-to-end run through the real app windows with AI off, AI on, Japanese mode, and Anki unreachable. It uses a throwaway `Kotonoha E2E` deck that is deleted afterwards, checks every result, prints timings, and writes window snapshots to `/tmp/kotonoha-e2e/`.
- `KOTONOHA_BENCH=1 KOTONOHA_BENCH_LABEL=before scripts/test.sh --filter AILatencyBenchmark`: AI i+1 latency benchmark with real Claude Code (about 50 Claude calls; `KOTONOHA_BENCH_ROUNDS`, default 5, sets the rounds). Each run is written to `/tmp/kotonoha-bench/<label>.jsonl`. Compare two runs with `python3 scripts/bench_compare.py before.jsonl after.jsonl [--words]` (ADR 0009).

## Data and licenses

- Example sentences: [Tatoeba](https://tatoeba.org), CC BY 2.0 FR, attached to JMdict entries by jmdict-simplified.
- Dictionary: [JMdict](https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project) and JMnedict by the Electronic Dictionary Research and Development Group, used under [CC BY-SA 4.0](https://www.edrdg.org/edrdg/licence.html). The JSON conversion is by [jmdict-simplified](https://github.com/scriptin/jmdict-simplified). The dictionary file is downloaded to `~/Library/Application Support/Kotonoha/` and is not part of this repository.
- Japanese definitions: [Japanese Wiktionary](https://ja.wiktionary.org) (日本語版ウィクショナリー) contributors, under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) and GFDL, extracted by [kaikki.org](https://kaikki.org/jawiktionary/) (wiktextract). Stored in the same local dictionary file.
- With AI on, i+1 examples are generated by Claude through your local Claude Code (Haiku 5.5). They count against your Claude plan's usage. Your Known-word list is read from Anki and cached in `~/Library/Application Support/Kotonoha/known-words.json`.

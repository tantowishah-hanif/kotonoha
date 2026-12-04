#!/usr/bin/env python3
"""Checks an E2E run's results.json (written by the app's E2E mode) and prints a report with timings."""

import json
import os
import statistics
import sys

out, mode = sys.argv[1], sys.argv[2]
results = json.load(open(os.path.join(out, "results.json")))
cases = {c["name"]: c for c in results["cases"]}
failures = []


def check(condition, message):
    if not condition:
        failures.append(message)


def BOLD_OK(sentence):
    return sentence.count("<b>") == 1 and sentence.count("</b>") == 1


def case(name):
    return cases.get(name, {})


# Input edge cases: never looked up, never sent.
check(case("empty").get("lookup") == "idle", "empty clipboard → idle")
for name in ("english", "too-long"):
    check(case(name).get("lookup") == "blocked", f"{name} → blocked")
check(case("sentence").get("lookup") == "sentence", "a sentence → extraction list, not a lookup")
check(
    {"要望", "確認", "対応", "方針", "検討"} <= set(case("sentence").get("candidates", [])),
    f"sentence words extracted ({case('sentence').get('candidates')})",
)
check(case("sentence").get("ai") == "idle", "the sentence itself is not sent to Claude")
check(case("long-katakana").get("word") == "ソフトウェアエンジニア", "long katakana word found")
for name in ("phrase-with-name", "phrase"):
    check(case(name).get("lookup") == "sentence", f"{case(name).get('text')} → broken into words ({case(name).get('lookup')})")
    check({"成長", "能力"} <= set(case(name).get("candidates", [])), f"{name}: 成長 and 能力 found ({case(name).get('candidates')})")
    check("ノート" not in case(name).get("candidates", []), f"{name}: no ノート fragment from ノートラス")
    check(case(name).get("canAskAI") is False, f"{name}: a sentence-like phrase can't be sent to AI whole")
check("300" in case("too-long").get("message", ""), "too-long → says it is over 300 characters, not 'words only'")
compound = case("katakana-compound")
check(compound.get("unknownWords") == ["テストサーバー"], f"テストサーバー listed whole as not in the dictionary ({compound.get('candidates')})")
check(not {"テスト", "サーバー"} & set(compound.get("candidates", [])), "no テスト / サーバー fragments")
slack = case("slack-emoji")
check(slack.get("lookup") == "sentence", f"Slack message with emoji codes → word list ({slack.get('lookup')})")
check(":" not in slack.get("shownText", ":"), "Slack emoji codes removed from the text")
check(case("unknown").get("canAskAI") is True, "ノートラス (one unknown word) can be asked")
check(case("name").get("lookup") == "name", "佐藤 → name")
check(case("unknown").get("lookup") == "notFound", "ノートラス → not found")
check(case("unknown").get("ai") == "idle", "ノートラス is not sent to Claude automatically")

# Japanese input method: the placeholder hides while text is being composed (not yet committed).
composing = results.get("composing", {})
check(composing.get("placeholderBefore") is True, f"composing: placeholder shown in an empty box ({composing})")
check(composing.get("placeholderWhileComposing") is False, f"composing: placeholder hidden while composing ({composing})")
check(composing.get("textWhileComposing") == "", "composing: marked text isn't looked up before it's committed")
check(composing.get("placeholderAfterCancel") is True, "composing: placeholder back after cancelling")
check(composing.get("textComposingOverWord") == "", f"composing: typing over the selected word drops it from the search ({composing})")
check(composing.get("boxAfterCancelOverWord") == "", f"composing: cancelling doesn't bring the copied word back ({composing})")

# Edit menu shortcuts in the search box: ⌘A selects everything, ⌘C copies, ⌫ clears, ⌘Z undoes that, ⌘V pastes.
edit = results.get("editShortcuts", {})
edit_text = edit.get("text", "")
if edit.get("activeThroughout") is not True:
    check(False, f"edit shortcuts not tested: another app kept focus, so key presses couldn't reach Kotonoha ({edit})")
else:
    check(bool(edit_text) and edit.get("selectedAfterSelectAll") == len(edit_text), f"⌘A selects the whole search box ({edit})")
    check(edit.get("copied") == edit_text, f"⌘C copies the selection ({edit})")
    check(edit.get("afterDelete") == "", f"⌘A then ⌫ clears the search box ({edit})")
    check(edit.get("afterUndo") == edit_text, f"⌘Z brings the cleared text back ({edit})")
    check(edit.get("afterPaste") == edit_text, f"⌘V pastes into the cleared search box ({edit})")
    check(edit.get("undoAfterClear") == "", f"⌘Z after the Clear button leaves the box empty, with no stale undo ({edit})")

# Screen lookup, from a rendered image onwards (the real screen is never captured in E2E).
screen = results.get("screenLookup", {})
screen_word, screen_sentence = screen.get("word", {}), screen.get("sentence", {})
screen_blank, screen_overlay = screen.get("blank", {}), screen.get("overlay", {})
check(screen_word.get("text") == "会議" and screen_word.get("word") == "会議", f"Screen lookup: 会議 read and looked up ({screen_word})")
check(screen_word.get("notice") is None, f"Screen lookup: no notice for a word ({screen_word.get('notice')})")
check(screen_word.get("secondTriggerIgnored") is True, "Screen lookup: a second trigger while one runs is ignored")
check(screen_sentence.get("text") == "会議の資料を共有しました", f"Screen lookup: sentence read ({screen_sentence.get('text')})")
check(screen_sentence.get("lookup") == "sentence", f"Screen lookup: sentence → word list ({screen_sentence.get('lookup')})")
check({"会議", "資料", "共有"} <= set(screen_sentence.get("candidates", [])), f"Screen lookup: sentence words ({screen_sentence.get('candidates')})")
check(screen_sentence.get("ai") == "idle", "Screen lookup: the recognized sentence is not sent to Claude")
check(screen_blank.get("text") == "" and screen_blank.get("lookup") == "idle", f"Screen lookup: blank selection → empty panel ({screen_blank})")
check(screen_blank.get("notice") in ("No text found in the selection.", "選択した範囲に文字が見つかりませんでした。"), f"Screen lookup: blank selection says no text found ({screen_blank.get('notice')})")
check(screen.get("column", {}).get("notice") in ("No horizontal text found. Vertical text can't be read.", "横書きの文字が見つかりませんでした。縦書きは読み取れません。"), f"Screen lookup: a tall empty selection says vertical text can't be read ({screen.get('column', {}).get('notice')})")
check(screen_overlay.get("text") == "来週の定例会議", f"Screen lookup: overlay crop reads only the selected line ({screen_overlay.get('text')})")
check({"来週", "定例", "会議"} <= set(screen_overlay.get("candidates", [])), f"Screen lookup: overlay crop's words ({screen_overlay.get('candidates')})")
check(screen.get("permissionNotice") is True, "Screen lookup: permission notice shown in an empty panel")
for name in ("panel-screen-word.png", "panel-screen-sentence.png", "panel-screen-blank.png",
             "panel-screen-overlay-crop.png", "panel-screen-permission.png", "panel-screen-column.png",
             "screen-overlay.png"):
    path = os.path.join(out, name)
    check(os.path.exists(path) and os.path.getsize(path) > 5000, f"snapshot {name}")

# Dictionary results.
check(case("inflected").get("word") == "検討", "検討させていただきます → 検討")
check(case("humble").get("word") == "伺う", "伺いました → 伺う")
check(case("humble").get("formality") == "Humble", "伺う is Humble")
check(case("homograph").get("entries") == 2, "生物 → 2 entries")
check(case("kana-only").get("lookup") == "found", "ありがとう found")
check(case("katakana").get("word") == "アサイン", "アサイン found")

found = [c for c in results["cases"] if c.get("lookup") == "found"]
lookup_ms = [c["lookupMs"] for c in found if c.get("lookupMs") is not None]
dup_ms = [c["duplicateMs"] for c in found if c.get("duplicateMs") is not None]
check(all(ms < 1000 for ms in lookup_ms), "dictionary result < 1 s for every word")

if mode == "ankidown":
    check(results["setup"].get("anki") is not None, "Anki unreachable is reported in the footer")
    check(len(found) >= 8, "dictionary still works without Anki")
    check(all(c.get("duplicate") == "unavailable" for c in found), "duplicate check reports 'couldn't check'")
    check(all(c.get("canAdd") is False for c in found), "Add is disabled without Anki")
    check(all(c.get("ai") == "idle" for c in results["cases"]), "AI off → nothing sent")
    print(f"--- ankidown: {len(found)} words looked up, setup: {results['setup'].get('anki')}")
    print(f"dictionary result: max {max(lookup_ms):.1f} ms")
    if failures:
        print(f"FAILED {len(failures)}:")
        for f in failures:
            print("  ✘", f)
        sys.exit(1)
    print("All checks passed.")
    sys.exit(0)

check(all(c.get("duplicate") != "unavailable" for c in found), "duplicate check ran (Anki reachable)")

if mode == "off":
    check(all(c.get("ai") == "idle" for c in results["cases"]), "AI off → nothing sent to Claude")
    check(case("no-example").get("exampleSource") == "none", "稟議 has no Tatoeba example")
    check(case("inflected").get("exampleSource") == "tatoeba", "検討 shows a Tatoeba example")
if mode in ("on", "ja"):
    check(results["setup"].get("claude") is None, f"Claude Code ready ({results['setup'].get('claude')})")
    ai_cases = [c for c in found if c["name"] not in ("homograph",)]
    for c in ai_cases:
        check(c.get("exampleSource") == "ai", f"{c['name']}: i+1 example arrived ({c.get('aiMessage') or c.get('ai')})")
    example_ms = [c["aiExampleMs"] for c in found if c.get("aiExampleMs") is not None]
    ask = {c["name"]: c for c in results.get("askAI", [])}
    check(any(k in ask.get("ask-name", {}).get("aiMessage", "") for k in ("Not a word", "単語ではありません")), f"Ask AI on ノートラス → not a word ({ask.get('ask-name', {}).get('aiMessage')})")
    check(ask.get("ask-compound", {}).get("exampleSource") == "ai", f"Ask AI on 未学習 → explanation ({ask.get('ask-compound', {}).get('aiMessage')})")
    check(BOLD_OK(ask.get("ask-compound", {}).get("exampleJa", "")), "Ask AI example marks the word")
    for c in found:
        if c.get("exampleSource") == "ai":
            check(c.get("wholeWord") is True, f"{c['name']}: AI example bolds a whole word, not part of a compound ({c.get('exampleJa')})")
    sw = results.get("entrySwitch", {})
    check(sw.get("firstStillRunning") is True, f"entry switch: switching back doesn't restart the call ({sw})")
    check(sw.get("firstSource") == "ai" and sw.get("secondSource") == "ai", f"entry switch: both entries got their AI example ({sw})")
    # Claude's response time varies (and a rejected sentence is asked again), so the wait is only reported:
    # the check is that switching back found the call already done or still running, not restarted.
    check(sw.get("secondContinued") is True, f"entry switch: second entry's call ran in the background, not restarted ({sw})")

extraction = results.get("extraction", {})
check(extraction.get("sentenceSentToAI") is False, "extraction: sentence not sent to Claude")
opened = extraction.get("opened", [])
check(len(opened) == 2 and extraction.get("panels") == 3, f"extraction: each ↗ opens one panel ({opened}, {extraction.get('panels')} panels)")
cands = extraction.get("candidates", [])
check(extraction.get("previewFirst") == (cands[0] if cands else None), f"Word preview starts on the first word ({extraction.get('previewFirst')})")
check(extraction.get("previewed") == (cands[1] if len(cands) > 1 else None), f"Word preview follows ↓ to the 2nd word ({extraction.get('previewed')})")
check(extraction.get("previewMeanings", 0) > 0, "Word preview shows the meanings")
check(extraction.get("previewOpenedPanels") is False, "previewing opens no panel and sends nothing")
check(all(o == "extraction" for o in extraction.get("openedOrigins", [])), "extraction: panels marked as extracted")
check(extraction.get("historyUnchanged") is True, "extraction: nothing saved to History")

history = results.get("history", {})
check(history.get("entries", 0) >= 8, f"History has the looked-up words ({history.get('entries')})")
check(history.get("extractedWordsInHistory") is False, "History has no words from extracted sentences")
if mode in ("on", "ja"):
    check(history.get("fromHistory") is True, "reopening 共有 comes from History")
    check(history.get("ai", "").startswith("idle"), "reopening from History makes no Claude call")
    check((history.get("lookupMs") or 999) < 100, f"reopen from History is instant ({history.get('lookupMs')} ms)")

if mode in ("on", "ja"):
    running = [c for c in found if c.get("aiRunning")]
    check(len(running) >= len(found) - 1, f"AI on: the AI call starts right away ({len(running)}/{len(found)} running at open)")
    check(
        all(c.get("exampleWhileRunning") == "" and c.get("sourceWhileRunning") == "none" for c in running),
        "AI on: progress shows while the call runs, no Tatoeba/old example "
        f"({[c['name'] for c in running if c.get('exampleWhileRunning')]})",
    )

if mode == "ja":
    check(results.get("japaneseUI") is True, "Japanese interface")
    check(results.get("explanationLanguage") == "japanese", "Japanese explanations")
    has_kana = lambda t: any("\u3040" <= ch <= "\u30ff" for ch in t)
    ja_found = [c for c in found if c.get("meaning")]
    check(
        sum(1 for c in ja_found if has_kana(c.get("meaning", ""))) >= len(ja_found) - 1,
        f"meanings are in Japanese ({[c.get('meaning', '')[:12] for c in ja_found if not has_kana(c.get('meaning', ''))]})",
    )
    check(all(c.get("translationShown") is False for c in found), "Japanese mode: the panel shows no example translation")
    ai_found = [c for c in found if c.get("exampleSource") == "ai"]
    check(all(c.get("exampleEn") for c in ai_found), "Japanese mode: the card still gets the English translation (hidden)")
    check(all(c.get("hint") and not has_kana(c["hint"]) for c in ai_found), f"Japanese mode: the EN→JP hint is English ({[c.get('hint') for c in ai_found if has_kana(c.get('hint', ''))]})")

add = results["add"]
check("added" in add.get("result", ""), f"add flow: {add.get('result')}")
check("blocked" in add.get("duplicateAfterwards", ""), "re-lookup after Add → Already in Anki")
check(add.get("canAddAfterwards") is False, "Add disabled after adding")
check("blocked" in add.get("duplicateAfterReselect", ""), f"re-selecting the added entry → still Already in Anki ({add.get('duplicateAfterReselect')})")
check(add.get("canAddAfterReselect") is False, "Add stays disabled after switching entries and back")
check(add.get("deckCardsAfter", 0) > add.get("deckCardsBefore", 0), f"deck card count refreshes after Add ({add.get('deckCardsBefore')} → {add.get('deckCardsAfter')})")

panels = results.get("panels", {})
check(panels.get("afterThreeWords") == 3, f"three words → three panels ({panels.get('afterThreeWords')})")
check(panels.get("cascaded") is True, "new panels cascade on top of the previous one")
check(panels.get("earlierPanelKeepsItsWord") is True, "earlier panel keeps its explanation")
check(panels.get("sameWordFocusesExisting") is True, "same word focuses its existing panel")
check(panels.get("cappedCount") == 5, f"panel count capped at 5 ({panels.get('cappedCount')})")
check(panels.get("closedAll") is True, "Close All Panels closes them")

hide = results.get("hideTranslation", {})
check(hide.get("hiddenFirst") is True, "hide translation: hidden behind a button at first")
check(hide.get("revealedAfterClick") is True, "hide translation: shown after clicking")
check(hide.get("hiddenForNextWord") is True, "hide translation: hidden again for the next word")

check(results.get("launchedAtLogin") is False, "launched by hand, not detected as a login launch")
login_item_log = os.path.join(out, "login-item.log")
check(os.path.exists(login_item_log) and "pid=" not in open(login_item_log).read(),
      "an E2E run never asks for the login item's status (it would point the login item at build/)")

st = results.get("sentenceTranslation", {})
check(st.get("sentence-translated", {}).get("translation", "").startswith("done("), f"sentence translation: shown above the words ({st.get('sentence-translated')})")
check(st.get("sentence-translation-hidden", {}).get("shown") is False, "sentence translation: hidden behind a button with the setting on")
check(st.get("sentence-needs-download", {}).get("translation", "").startswith("needsDownload"), "sentence translation: asks to download the language pack")
check(all(v.get("ai") == "idle" for k, v in st.items() if isinstance(v, dict)), "sentence translation: nothing sent to AI")
check(st.get("historyUnchanged") is True, "sentence translation: nothing saved to History")
for c in results["cases"]:
    if c.get("lookup") == "sentence":
        check(c.get("translation", "") != "idle", f"{c['name']}: translation attempted on this Mac ({c.get('translation')})")

deck = results.get("deckChange", {})
first, second = deck.get("firstMove", {}), deck.get("secondMove", {})
check(not deck.get("error"), f"deck change: no error ({deck.get('error')})")
check(first.get("moved") == 1 and first.get("deckNow") == "Kotonoha E2E Group::Moved", f"deck change: Kotonoha's card moved to the new deck ({first})")
check(first.get("otherCardStayed") is True and first.get("removedOld") is False, "deck change: another note type's card stays, so the old deck is kept")
check(second.get("asksFirst") is True, "deck change: an existing deck with other cards needs confirmation")
check(second.get("moved") == 1 and second.get("removedOld") is True and second.get("movedDeckGone") is True, f"deck change: the deck Kotonoha created is removed once empty ({second})")
check(second.get("groupKept") is True, "deck change: the parent (group) deck is never removed")
check(second.get("otherDeckCards") == "1+1" and second.get("otherDeckCreatedByKotonoha") is False, f"deck change: existing deck keeps its card and is never marked as Kotonoha's ({second.get('otherDeckCards')})")

library = results["library"]
check(library.get("state") == "loaded", f"Library loaded ({library.get('state')})")
check("(edited by E2E)" in library.get("savedMeaning", ""), "Library edit saved to Anki")
check(library.get("savedCards") == 2, f"Library: ticking EN→JP added a card (cards: {library.get('savedCards')})")
check(library.get("deleted") is True, "Library delete removed the note")

for c in results["cases"]:
    path = os.path.join(out, c["snapshot"])
    check(os.path.exists(path) and os.path.getsize(path) > 5000, f"snapshot {c['snapshot']}")
for name in ("library.png", "library-edited.png", "settings.png", "add-done.png", "add-again.png",
             "extraction.png", "history.png", "history-reopen.png", "translation-hidden.png",
             "translation-revealed.png", "panel-sentence-translated.png",
             "panel-sentence-translation-hidden.png", "panel-sentence-needs-download.png"):
    path = os.path.join(out, name)
    check(os.path.exists(path) and os.path.getsize(path) > 5000, f"snapshot {name}")

print(f"--- AI {mode}: {len(results['cases'])} lookups, known words: {results['setup'].get('knownWords')}")
if lookup_ms:
    print(f"dictionary result: max {max(lookup_ms):.1f} ms, median {statistics.median(lookup_ms):.1f} ms")
if dup_ms:
    print(f"duplicate check:   max {max(dup_ms):.0f} ms, median {statistics.median(dup_ms):.0f} ms")
if mode in ("on", "ja") and example_ms:
    under = sum(1 for ms in example_ms if ms < 3000)
    print(
        f"i+1 example:       median {statistics.median(example_ms) / 1000:.1f} s, max {max(example_ms) / 1000:.1f} s, "
        f"under 3 s: {under}/{len(example_ms)}"
    )
    # Done = the call finished and Add is enabled; with finish-at-result (ADR 0009) it follows the example closely.
    done_ms = [c["aiDoneMs"] for c in found if c.get("aiDoneMs") is not None]
    if done_ms:
        print(f"i+1 done:          median {statistics.median(done_ms) / 1000:.1f} s, max {max(done_ms) / 1000:.1f} s")
    for c in found:
        if c.get("aiExampleMs") is not None:
            done = f"done {c['aiDoneMs'] / 1000:4.1f} s" if c.get("aiDoneMs") is not None else ""
            print(f"  {c['name']:14s} {c['aiExampleMs'] / 1000:4.1f} s  {done}  {c.get('exampleJa', '')}")
    for c in results.get("askAI", []):
        print(f"  Ask AI {c['text']}: {c.get('askSeconds', 0):.1f} s → {c.get('word') or c.get('aiMessage')} {c.get('meaning', '')}")
print(f"add: {add.get('word')} → {add.get('result')}; library: {library}")
print(f"panels: {panels}")
print(f"extraction: {extraction.get('candidates')} → opened {extraction.get('opened')} in {extraction.get('extractMs'):.1f} ms" if extraction.get("extractMs") is not None else f"extraction: {extraction}")
print(f"history: {history.get('entries')} entries, reopen 共有 from history={history.get('fromHistory')} in {history.get('lookupMs')} ms")
if failures:
    print(f"FAILED {len(failures)}:")
    for f in failures:
        print("  ✘", f)
    sys.exit(1)
print("All checks passed.")

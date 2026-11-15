#!/usr/bin/env python3
"""Download JMdict (English, with Tatoeba examples) and JMnedict from jmdict-simplified, plus Japanese definitions from
Japanese Wiktionary (kaikki.org), and build Kotonoha's SQLite dictionary.

Usage: python3 -I scripts/build-dictionary.py [output.sqlite]
Default output: ~/Library/Application Support/Kotonoha/dictionary.sqlite

Data: JMdict and JMnedict by the Electronic Dictionary Research and Development Group (EDRDG),
CC BY-SA 4.0 (https://www.edrdg.org/edrdg/licence.html); example sentences from Tatoeba (https://tatoeba.org),
CC BY 2.0 FR; JSON conversion by scriptin/jmdict-simplified. Japanese definitions from Japanese Wiktionary
(https://ja.wiktionary.org), CC BY-SA 4.0 and GFDL, extracted by kaikki.org (wiktextract).
"""

import gzip
import json
import os
import re
import sqlite3
import sys
import tempfile
import urllib.request
import zipfile

RELEASES = "https://api.github.com/repos/scriptin/jmdict-simplified/releases/latest"
DEFAULT_OUTPUT = os.path.expanduser("~/Library/Application Support/Kotonoha/dictionary.sqlite")
WIKTIONARY = "https://kaikki.org/jawiktionary/raw-wiktextract-data.jsonl.gz"
# "たなおろしの漢字表記。": the entry only points at another spelling.
REDIRECT = re.compile(r"^「?(.+?)」?の(?:漢字|旧字体|異体字)?表記。?$")
# "（くすう）細工や…": a sense that belongs to one of the word's readings.
READING_NOTE = re.compile(r"^[（(]([ぁ-ゖァ-ヺー・]+)[）)]\s*")
KANA = re.compile(r"^[ぁ-ゖァ-ヺー]+$")
MAX_SENSES = 5


def download_assets(workdir):
    with urllib.request.urlopen(RELEASES, timeout=30) as response:
        release = json.load(response)
    wanted = {"jmdict-examples-eng-3": None, "jmnedict-all-3": None}
    for asset in release["assets"]:
        for prefix in wanted:
            if asset["name"].startswith(prefix) and asset["name"].endswith(".json.zip"):
                wanted[prefix] = asset
    paths = {}
    for prefix, asset in wanted.items():
        if asset is None:
            sys.exit(f"Release {release['tag_name']} has no {prefix}*.json.zip asset")
        target = os.path.join(workdir, asset["name"])
        print(f"Downloading {asset['name']} ({asset['size'] / 1e6:.1f} MB)…", flush=True)
        urllib.request.urlretrieve(asset["browser_download_url"], target)
        paths[prefix] = target
    return release["tag_name"], paths


def download_wiktionary(workdir):
    target = os.path.join(workdir, "jawiktionary.jsonl.gz")
    print("Downloading Japanese Wiktionary definitions (~65 MB)…", flush=True)
    try:
        urllib.request.urlretrieve(WIKTIONARY, target)
    except OSError as error:
        print(f"Skipping Japanese definitions ({error}); Japanese mode will fall back to AI.", flush=True)
        return None
    return target


def hiragana(text):
    return "".join(chr(ord(c) - 0x60) if "ァ" <= c <= "ヶ" else c for c in text)


def load_wiktionary(path):
    """Japanese entries of Japanese Wiktionary: word → [(readings, glosses)]."""
    index = {}
    with gzip.open(path, "rt", encoding="utf-8") as lines:
        for line in lines:
            if '"lang_code": "ja"' not in line:
                continue
            entry = json.loads(line)
            if entry.get("lang_code") != "ja" or not entry.get("word"):
                continue
            readings = {
                hiragana(f["form"]) for f in entry.get("forms") or [] if "transliteration" in (f.get("tags") or [])
            }
            # A sub-sense lists its parent first; the last gloss is the specific one.
            glosses = [s["glosses"][-1] for s in entry.get("senses", []) if s.get("glosses")]
            if not glosses:
                continue
            index.setdefault(entry["word"], []).append((readings, glosses))
            # A kana headword (しめきる) lists its kanji spellings (締め切る, 閉め切る): index those too.
            if KANA.match(entry["word"]):
                for form in entry.get("forms") or []:
                    if "kanji" in (form.get("tags") or []):
                        index.setdefault(form["form"], []).append(({hiragana(entry["word"])}, glosses))
    return index


def japanese_definition(index, word, reading, depth=0):
    """The Japanese senses of `word` read as `reading`, following "…の漢字表記" pointers."""
    reading = hiragana(reading)
    for readings, glosses in index.get(word, []):
        if readings and reading not in readings:
            continue
        senses = []
        for gloss in glosses:
            note = READING_NOTE.match(gloss)
            if note:
                if hiragana(note.group(1)) != reading:
                    continue
                gloss = gloss[note.end():]
            if gloss and not REDIRECT.match(gloss):
                senses.append(gloss)
        if senses:
            return senses[:MAX_SENSES]
        if depth < 2:
            for gloss in glosses:
                target = REDIRECT.match(gloss)
                # "いきものの漢字表記" on 生物 doesn't define なまもの.
                if target and not (KANA.match(target.group(1)) and hiragana(target.group(1)) != reading):
                    found = japanese_definition(index, target.group(1), reading, depth + 1)
                    if found:
                        return found
    return None


def entry_definition(index, word):
    """Japanese senses for a JMdict entry: its kanji forms first, then (kana-only words) its readings."""
    for kanji in word["kanji"]:
        for kana in word["kana"]:
            if "*" in kana["appliesToKanji"] or kanji["text"] in kana["appliesToKanji"]:
                found = japanese_definition(index, kanji["text"], kana["text"])
                if found:
                    return found
    if not word["kanji"]:
        for kana in word["kana"]:
            found = japanese_definition(index, kana["text"], kana["text"])
            if found:
                return found
    return None


def load_zipped_json(path):
    with zipfile.ZipFile(path) as archive:
        name = next(n for n in archive.namelist() if n.endswith(".json"))
        with archive.open(name) as handle:
            return json.load(handle)


def example(entry):
    sentences = {s["lang"]: s["text"] for s in entry["sentences"]}
    if "jpn" not in sentences or "eng" not in sentences:
        return None
    return {"w": entry["text"], "ja": sentences["jpn"], "en": sentences["eng"]}


def compact_entry(word):
    return {
        "k": [k["text"] for k in word["kanji"]],
        "r": [{"t": r["text"], "k": r["appliesToKanji"]} for r in word["kana"]],
        "s": [
            {
                "p": s["partOfSpeech"],
                "m": s["misc"],
                "g": [g["text"] for g in s["gloss"] if g["lang"] == "eng"],
                "ak": s["appliesToKanji"],
                "ar": s["appliesToKana"],
                # Tatoeba pairs: the form used in the sentence, the Japanese sentence, its English translation.
                "x": [example(e) for e in s.get("examples", [])[:1] if example(e)],
            }
            for s in word["sense"]
        ],
    }


def build(output, version, jmdict, jmnedict, wiktionary):
    os.makedirs(os.path.dirname(output), exist_ok=True)
    partial = output + ".partial"
    if os.path.exists(partial):
        os.remove(partial)
    db = sqlite3.connect(partial)
    db.executescript(
        """
        CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE entries(id INTEGER PRIMARY KEY, common INTEGER NOT NULL, data TEXT NOT NULL);
        CREATE TABLE forms(text TEXT NOT NULL, entry_id INTEGER NOT NULL);
        CREATE TABLE names(text TEXT PRIMARY KEY, type TEXT NOT NULL) WITHOUT ROWID;
        -- Definitions in other languages than JMdict's English glosses, one row per entry and language code.
        CREATE TABLE definitions(
            entry_id INTEGER NOT NULL, lang TEXT NOT NULL, senses TEXT NOT NULL, PRIMARY KEY (entry_id, lang)
        ) WITHOUT ROWID;
        """
    )
    defined = 0
    for word in jmdict["words"]:
        entry_id = int(word["id"])
        common = any(f["common"] for f in word["kanji"] + word["kana"])
        db.execute(
            "INSERT INTO entries VALUES (?, ?, ?)",
            (entry_id, int(common), json.dumps(compact_entry(word), ensure_ascii=False, separators=(",", ":"))),
        )
        forms = {f["text"] for f in word["kanji"] + word["kana"]}
        db.executemany("INSERT INTO forms VALUES (?, ?)", [(text, entry_id) for text in forms])
        senses = entry_definition(wiktionary, word) if wiktionary else None
        if senses:
            defined += 1
            db.execute(
                "INSERT INTO definitions VALUES (?, 'ja', ?)",
                (entry_id, json.dumps(senses, ensure_ascii=False, separators=(",", ":"))),
            )
    for word in jmnedict["words"]:
        kind = next((t for tr in word["translation"] for t in tr["type"]), "name")
        texts = {f["text"] for f in word["kanji"] + word["kana"]}
        db.executemany("INSERT OR IGNORE INTO names VALUES (?, ?)", [(text, kind) for text in texts])
    db.executescript("CREATE INDEX forms_text ON forms(text);")
    db.executemany(
        "INSERT INTO meta VALUES (?, ?)",
        [
            ("source", f"jmdict-simplified {version}"),
            (
                "license",
                "JMdict/JMnedict © EDRDG, CC BY-SA 4.0; examples © Tatoeba, CC BY 2.0 FR; "
                "Japanese definitions © Japanese Wiktionary contributors, CC BY-SA 4.0 / GFDL",
            ),
        ],
    )
    total = len(jmdict["words"])
    print(f"Japanese definitions for {defined} of {total} entries ({defined / total:.0%}).", flush=True)
    db.commit()
    db.execute("VACUUM")
    db.close()
    os.replace(partial, output)


def main():
    output = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_OUTPUT
    with tempfile.TemporaryDirectory(prefix="kotonoha-dict-") as workdir:
        version, paths = download_assets(workdir)
        print("Reading JMdict…", flush=True)
        jmdict = load_zipped_json(paths["jmdict-examples-eng-3"])
        print("Reading JMnedict…", flush=True)
        jmnedict = load_zipped_json(paths["jmnedict-all-3"])
        wiktionary_path = download_wiktionary(workdir)
        wiktionary = None
        if wiktionary_path:
            print("Reading Japanese Wiktionary…", flush=True)
            wiktionary = load_wiktionary(wiktionary_path)
        print("Building SQLite…", flush=True)
        build(output, version, jmdict, jmnedict, wiktionary)
    print(f"Dictionary ready: {output} ({os.path.getsize(output) / 1e6:.0f} MB, {version})")


if __name__ == "__main__":
    main()

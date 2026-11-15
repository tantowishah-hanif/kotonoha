#!/usr/bin/env python3
"""Download JMdict (English, with Tatoeba examples) and JMnedict from jmdict-simplified and build Kotonoha's SQLite dictionary.

Usage: python3 -I scripts/build-dictionary.py [output.sqlite]
Default output: ~/Library/Application Support/Kotonoha/dictionary.sqlite

Data: JMdict and JMnedict by the Electronic Dictionary Research and Development Group (EDRDG),
CC BY-SA 4.0 (https://www.edrdg.org/edrdg/licence.html); example sentences from Tatoeba (https://tatoeba.org),
CC BY 2.0 FR; JSON conversion by scriptin/jmdict-simplified.
"""

import json
import os
import sqlite3
import sys
import tempfile
import urllib.request
import zipfile

RELEASES = "https://api.github.com/repos/scriptin/jmdict-simplified/releases/latest"
DEFAULT_OUTPUT = os.path.expanduser("~/Library/Application Support/Kotonoha/dictionary.sqlite")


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


def build(output, version, jmdict, jmnedict):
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
        """
    )
    for word in jmdict["words"]:
        entry_id = int(word["id"])
        common = any(f["common"] for f in word["kanji"] + word["kana"])
        db.execute(
            "INSERT INTO entries VALUES (?, ?, ?)",
            (entry_id, int(common), json.dumps(compact_entry(word), ensure_ascii=False, separators=(",", ":"))),
        )
        forms = {f["text"] for f in word["kanji"] + word["kana"]}
        db.executemany("INSERT INTO forms VALUES (?, ?)", [(text, entry_id) for text in forms])
    for word in jmnedict["words"]:
        kind = next((t for tr in word["translation"] for t in tr["type"]), "name")
        texts = {f["text"] for f in word["kanji"] + word["kana"]}
        db.executemany("INSERT OR IGNORE INTO names VALUES (?, ?)", [(text, kind) for text in texts])
    db.executescript("CREATE INDEX forms_text ON forms(text);")
    db.executemany(
        "INSERT INTO meta VALUES (?, ?)",
        [
            ("source", f"jmdict-simplified {version}"),
            ("license", "JMdict/JMnedict © EDRDG, CC BY-SA 4.0; examples © Tatoeba, CC BY 2.0 FR"),
        ],
    )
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
        print("Building SQLite…", flush=True)
        build(output, version, jmdict, jmnedict)
    print(f"Dictionary ready: {output} ({os.path.getsize(output) / 1e6:.0f} MB, {version})")


if __name__ == "__main__":
    main()

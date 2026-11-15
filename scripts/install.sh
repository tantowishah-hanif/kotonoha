#!/bin/bash
# One-step install: builds Kotonoha.app into ~/Applications and downloads the dictionary (first run only).
# Usage: scripts/install.sh [--update-dictionary]
set -euo pipefail
cd "$(dirname "$0")/.."

if ! xcode-select -p >/dev/null 2>&1; then
    echo "Command Line Tools are missing. Run: xcode-select --install   (then run this script again)"
    exit 1
fi

echo "==> Preparing the local signing certificate…"
scripts/signing-identity.sh

echo "==> Building Kotonoha…"
scripts/bundle.sh >/dev/null

echo "==> Installing to ~/Applications…"
mkdir -p "$HOME/Applications"
pkill -f 'Kotonoha.app/Contents/MacOS/Kotonoha' || true
# Wait for the old instance to exit; `open` fails while it is still shutting down.
for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -f 'Kotonoha.app/Contents/MacOS/Kotonoha' >/dev/null || break
    sleep 0.5
done
rm -rf "$HOME/Applications/Kotonoha.app"
# The app used to be called KotobaBar: stop and remove the old copy (its settings and data move on first launch).
pkill -f 'KotobaBar.app/Contents/MacOS/KotobaBar' || true
rm -rf "$HOME/Applications/KotobaBar.app"
cp -R build/Kotonoha.app "$HOME/Applications/"

# Renamed from KotobaBar: bring its data folder along before checking for the dictionary.
support="$HOME/Library/Application Support"
if [ -d "$support/KotobaBar" ] && [ ! -e "$support/Kotonoha" ]; then
    mv "$support/KotobaBar" "$support/Kotonoha"
fi

dictionary="$support/Kotonoha/dictionary.sqlite"
if [ ! -f "$dictionary" ] || [ "${1:-}" = "--update-dictionary" ]; then
    echo "==> Downloading the dictionary (JMdict + Tatoeba examples + JMnedict + Japanese Wiktionary, ~90 MB, ~2 min)…"
    python3 -I scripts/build-dictionary.py
fi

open "$HOME/Applications/Kotonoha.app"

echo
echo "Kotonoha is running. Press ⌥Space to open it. Still needed if you haven't yet:"
command -v claude >/dev/null 2>&1 || echo "  - Install Claude Code, then run 'claude' once to log in."
curl -s -m 2 127.0.0.1:8765 -d '{"action":"version","version":6}' >/dev/null 2>&1 \
    || echo "  - Open Anki and install AnkiConnect: Tools → Add-ons → Get Add-ons → 2055492159, then restart Anki."
echo "The panel's footer lists anything else that is missing."

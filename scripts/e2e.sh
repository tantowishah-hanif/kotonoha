#!/bin/bash
# End-to-end test through the real app windows, with AI off and on. Uses a throwaway deck ("Kotonoha E2E")
# that is deleted afterwards. Needs Anki + AnkiConnect running; the AI run also needs a logged-in Claude Code.
# Usage: scripts/e2e.sh [off|on|ja|ankidown|all]   (default: all). Output: /tmp/kotonoha-e2e/<mode>/
# "ja" = AI on with Japanese explanations and the Japanese interface. History goes to a temp file, never the real one.
# "ankidown" points the app at a closed port to check behavior when Anki is unreachable.
set -euo pipefail
cd "$(dirname "$0")/.."

modes="${1:-all}"
[ "$modes" = "all" ] && modes="off on ja ankidown"
deck="Kotonoha E2E"
out=/tmp/kotonoha-e2e

scripts/bundle.sh >/dev/null
binary=build/Kotonoha.app/Contents/MacOS/Kotonoha

# The app under test shares the real app's defaults domain. Settings the E2E flows change are put back on exit,
# even when a run is killed or times out (the app's own `defer`s don't run then).
domain=dev.kotonoha.Kotonoha
saved_settings=$(mktemp -t kotonoha-e2e-settings)
defaults export "$domain" "$saved_settings" 2>/dev/null || rm -f "$saved_settings"

restore_settings() {
    [ -f "$saved_settings" ] || return 0
    current=$(mktemp -t kotonoha-e2e-current)
    defaults export "$domain" "$current" 2>/dev/null || return 0
    python3 -I - "$saved_settings" "$current" <<'PY'
import plistlib, sys
saved_path, current_path = sys.argv[1:3]
with open(saved_path, "rb") as f: saved = plistlib.load(f)
with open(current_path, "rb") as f: current = plistlib.load(f)
for key in ("checkedDecks", "keepHistory", "hideTranslation", "createdDecks"):
    if key in saved: current[key] = saved[key]
    else: current.pop(key, None)
with open(current_path, "wb") as f: plistlib.dump(current, f)
PY
    defaults import "$domain" "$current"
    rm -f "$current" "$saved_settings"
}

cleanup() {
    curl -s -m 5 127.0.0.1:8765 \
        -d "{\"action\":\"deleteDecks\",\"version\":6,\"params\":{\"decks\":[\"$deck\",\"Kotonoha E2E Deck\",\"Kotonoha E2E Group\",\"Kotonoha E2E Other\"],\"cardsToo\":true}}" >/dev/null || true
}
trap 'cleanup; restore_settings' EXIT

status=0
for mode in $modes; do
    ai=NO; lang=english; ui=english
    [ "$mode" = "on" ] && ai=YES
    [ "$mode" = "ja" ] && { ai=YES; lang=japanese; ui=japanese; }
    anki=http://127.0.0.1:8765; [ "$mode" = "ankidown" ] && anki=http://127.0.0.1:9
    cleanup  # each mode starts without leftover E2E decks
    rm -rf "$out/$mode"
    echo "==> E2E: $mode"
    mkdir -p "$out/$mode"
    started=$(date '+%Y-%m-%d %H:%M:%S')
    "$binary" -E2EOutput "$out/$mode" -KotonohaDeck "$deck" -aiEnabled "$ai" -AnkiConnectURL "$anki" \
        -explanationLanguage "$lang" -appLanguage "$ui" -HistoryFile "$out/$mode/history.json" >/dev/null 2>&1 &
    pid=$!
    for _ in $(seq 1 600); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
    if kill -0 "$pid" 2>/dev/null; then kill "$pid"; echo "timed out"; status=1; continue; fi
    # macOS points the login item at whichever copy asks for its status; the daemon logs that copy's pid.
    /usr/bin/log show --style compact --start "$started" --predicate \
        "process == \"backgroundtaskmanagementd\" AND eventMessage CONTAINS \"pid=$pid,\"" \
        >"$out/$mode/login-item.log" 2>/dev/null || true
    python3 -I scripts/e2e_check.py "$out/$mode" "$mode" || status=1
done
exit $status

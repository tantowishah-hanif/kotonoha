#!/bin/bash
# Builds a release binary and wraps it in a signed Kotonoha.app (local identity when present, else ad-hoc;
# no Xcode needed).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
bin_path="$(swift build -c release --show-bin-path)"

app="build/Kotonoha.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_path/Kotonoha" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"  # drawn by scripts/make-icon.swift
# Sign with the stable local identity when present (keeps the login item and other per-app records stable
# across rebuilds; created by scripts/signing-identity.sh), otherwise ad-hoc.
if security find-certificate -c "Kotonoha Local" >/dev/null 2>&1; then
    # The keychain sometimes refuses the first signature after a while idle (errSecInternalComponent); the
    # second attempt succeeds.
    codesign --force --sign "Kotonoha Local" "$app" || { sleep 1; codesign --force --sign "Kotonoha Local" "$app"; }
else
    codesign --force --sign - "$app"
fi

echo "$app"

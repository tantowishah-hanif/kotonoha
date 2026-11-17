#!/bin/bash
# Creates a self-signed "Kotonoha Local" code-signing identity in the login keychain (once).
# Why: macOS ties the login item and other per-app records to the app's signature. Ad-hoc signatures change
# with every build, so each reinstall would look like a new app; a stable local identity keeps them.
# The key never leaves the keychain: the temporary files are deleted, nothing is written to the repo.
set -euo pipefail

name="Kotonoha Local"
keychain="$HOME/Library/Keychains/login.keychain-db"

# Lets codesign use the key without a keychain prompt on every build. macOS asks for the login password once
# (typed in Terminal; it isn't stored anywhere).
allow_codesign() {
    echo "macOS needs your login password once so codesign can use the \"$name\" certificate without asking again."
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -l "$name" "$keychain" >/dev/null
}

if security find-certificate -c "$name" >/dev/null 2>&1; then
    # Existing certificate that still prompts on every build: scripts/signing-identity.sh --allow-codesign
    [ "${1:-}" = "--allow-codesign" ] && allow_codesign
    exit 0
fi

# macOS's own openssl (LibreSSL) writes PKCS#12 files the keychain can import; Homebrew's OpenSSL 3+ defaults
# to algorithms it can't, so force the legacy ones if that is what's on hand.
ssl=/usr/bin/openssl
p12_algorithms=()
if ! "$ssl" version 2>/dev/null | grep -q LibreSSL; then
    ssl=openssl
    p12_algorithms=(-keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1)
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cat >"$work/openssl.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

"$ssl" req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$work/openssl.cnf" \
    -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
# A random one-time password just for the import file (deleted with $work).
pass=$("$ssl" rand -hex 16)
"$ssl" pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" -name "$name" \
    ${p12_algorithms[@]+"${p12_algorithms[@]}"} -out "$work/identity.p12" -passout "pass:$pass" 2>/dev/null
security import "$work/identity.p12" -k "$keychain" -P "$pass" -T /usr/bin/codesign >/dev/null
echo "Created the \"$name\" signing certificate in your login keychain."
allow_codesign

#!/bin/bash
# Command Line Tools ship Swift Testing outside the default search paths; plain `swift test` fails with "no such module 'Testing'".
set -euo pipefail
cd "$(dirname "$0")/.."

dev=/Library/Developer/CommandLineTools/Library/Developer
swift test \
    -Xswiftc -F -Xswiftc "$dev/Frameworks" \
    -Xlinker -F -Xlinker "$dev/Frameworks" \
    -Xlinker -rpath -Xlinker "$dev/Frameworks" \
    -Xlinker -rpath -Xlinker "$dev/usr/lib" \
    "$@"

#!/bin/bash
# Runs the DrumCore package tests on macOS. Arguments go straight to `swift test`, e.g. --filter TimingTests.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Full Xcode finds Swift Testing by itself. The Command Line Tools keep it outside the default search paths, so when
# they are the selected developer directory the compiler and the test binary have to be told where it is. They also ship
# the Foundation overlay for Swift Testing without its module, so a test importing both needs overlays switched off.
frameworks="$(xcode-select -p)/Library/Developer/Frameworks"
if [[ -d "$frameworks/Testing.framework" ]]; then
  set -- \
    -Xswiftc -F -Xswiftc "$frameworks" \
    -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays \
    -Xlinker -rpath -Xlinker "$frameworks" \
    "$@"
fi

exec swift test --package-path Packages/DrumCore "$@"

#!/bin/bash
# Runs the DrumCore package tests on macOS. Arguments go straight to `swift test`, e.g. --filter TimingTests.
# Without arguments it runs them all, and then once more in a release build the ones that check that rendering never
# allocates memory.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Full Xcode finds Swift Testing by itself. The Command Line Tools keep it outside the default search paths, so when
# they are the selected developer directory the compiler and the test binary have to be told where it is. They also ship
# the Foundation overlay for Swift Testing without its module, so a test importing both needs overlays switched off.
frameworks="$(xcode-select -p)/Library/Developer/Frameworks"
flags=()
if [[ -d "$frameworks/Testing.framework" ]]; then
  flags=(
    -Xswiftc -F -Xswiftc "$frameworks"
    -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays
    -Xlinker -rpath -Xlinker "$frameworks"
  )
fi

run() {
  # Written this way because macOS's bash 3.2 takes an empty array for an unset variable.
  swift test --package-path Packages/DrumCore ${flags[@]+"${flags[@]}"} "$@"
}

run "$@"
if [[ $# -eq 0 ]]; then
  run -c release -Xswiftc -enable-testing --filter RenderAllocationTests
fi

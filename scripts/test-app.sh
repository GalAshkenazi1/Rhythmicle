#!/bin/bash
# Generates the Xcode project, then runs the app's unit and UI tests on the simulator named in scripts/sim-name.txt.
# Needs full Xcode and XcodeGen. Arguments go straight to `xcodebuild test`, e.g. -only-testing:AppUITests.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

xcodegen generate
exec xcodebuild test \
  -project DrumCircle.xcodeproj \
  -scheme DrumCircle \
  -destination "platform=iOS Simulator,name=$(<scripts/sim-name.txt)" \
  "$@"

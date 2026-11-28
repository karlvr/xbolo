#!/bin/bash
#
# Builds the simulator and the Standard Autopilot robot in the Release
# configuration with the compilation condition FIGHT_TUNING, in a separate
# build folder. A robot built this way reads the constants of its fight
# controller from the JSON file that the environment variable XBFIGHTPARAMS
# names (see FightParameters.swift). Prints the path of xbolo-sim.
#
# Usage: Simulator/build-tuning.sh [BUILD_FOLDER]
#
set -euo pipefail
cd "$(dirname "$0")/.."

folder="${1:-${TMPDIR:-/tmp}/xbolo-tuning-build}"
mise exec -- xcodegen generate > /dev/null
xcodebuild -project XBolo.xcodeproj -scheme "XBolo Sim" -configuration Release -derivedDataPath "$folder" \
	SWIFT_ACTIVE_COMPILATION_CONDITIONS=FIGHT_TUNING build -quiet
echo "$folder/Build/Products/Release/xbolo-sim"

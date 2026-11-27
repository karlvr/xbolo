#!/bin/bash
#
# Generates the Xcode project and builds the simulator and the Standard
# Autopilot robot in the Release configuration. Prints the path of xbolo-sim.
#
set -euo pipefail
cd "$(dirname "$0")/.."

mise exec -- xcodegen generate > /dev/null
xcodebuild -project XBolo.xcodeproj -scheme "XBolo Sim" -configuration Release build -quiet
products=$(xcodebuild -project XBolo.xcodeproj -scheme "XBolo Sim" -configuration Release -showBuildSettings 2> /dev/null \
	| awk -F ' = ' '/^ *BUILT_PRODUCTS_DIR = / { print $2; exit }')
echo "$products/xbolo-sim"

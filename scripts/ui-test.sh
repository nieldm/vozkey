#!/bin/sh
# Builds the iOS app for the booted simulator and runs the Maestro flows in ios-app/maestro.
# Usage: scripts/ui-test.sh [flow.yaml]   (no flow: every flow; needs maestro and a JDK; Homebrew openjdk@17 is picked up)
#        VOZKEY_SIMULATOR_ID=<udid> scripts/ui-test.sh …   on that simulator, not the first booted one
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root/ios-app"
sim=${VOZKEY_SIMULATOR_ID:-$(xcrun simctl list devices booted | grep -oE '[0-9A-F-]{36}' | head -1)}
[ -n "$sim" ] || { echo "Arranca un simulador primero"; exit 1; }
"$root/scripts/build-onnxruntime.sh"
xcodegen generate -q
xcodebuild build -project VozKey.xcodeproj -scheme VozKey -destination "id=$sim" -derivedDataPath build-sim -quiet
xcrun simctl install "$sim" build-sim/Build/Products/Debug-iphonesimulator/VozKey.app
[ -d /opt/homebrew/opt/openjdk@17 ] && export JAVA_HOME=/opt/homebrew/opt/openjdk@17 PATH="/opt/homebrew/opt/openjdk@17/bin:$PATH"
export MAESTRO_DISABLE_UPDATE_CHECK=true MAESTRO_CLI_NO_ANALYTICS=1
# --device: otherwise Maestro may pick a connected physical iPhone.
maestro --device "$sim" test "${1:-maestro/}"

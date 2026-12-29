#!/bin/sh
# Builds the iOS app for a phone reached through RoamRun, installs it, launches it and saves a screenshot.
# Usage: scripts/device-run.sh <roamrun device name> [screenshot.png]
set -e
name=${1:?"Uso: scripts/device-run.sh <dispositivo de roamrun> [captura.png]"}
shot=${2:-/tmp/vozkey-device.png}
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root/ios-app"
status=$(mktemp)
roamrun up "$name" -d >/dev/null 2>&1 || true
if ! roamrun status "$name" --wait 60 --json > "$status"; then
  roamrun doctor "$name"; exit 1
fi
udid=$(jq -er '.[0].udid // empty' "$status")
jq -e '.[0].locked == false' "$status" >/dev/null || { echo "Desbloquea el iPhone y deja la pantalla encendida"; exit 1; }
# The signing keychain from setup-signing-keychain.sh, if set up: lets shells without a GUI session sign.
secret="$HOME/.config/vozkey/signing-keychain-pass"
[ -f "$secret" ] && security unlock-keychain -p "$(cat "$secret")" vozkey-signing.keychain-db
"$root/scripts/build-onnxruntime.sh"
xcodegen generate -q
xcodebuild build -project VozKey.xcodeproj -scheme VozKey -destination "platform=iOS,id=$udid" \
  -derivedDataPath build-dev -allowProvisioningUpdates -quiet
xcrun devicectl device install app --device "$udid" build-dev/Build/Products/Debug-iphoneos/VozKey.app >/dev/null
xcrun devicectl device process launch --terminate-existing --device "$udid" com.nieldm.vozkey >/dev/null
sleep 3
roamrun screenshot "$name" "$shot"

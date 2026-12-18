#!/bin/sh
# Builds the Mac menu bar app (Release), replaces /Applications/VozKeyMac.app and relaunches it.
# Signs with the Apple Development identity so macOS keeps the Accessibility permission between
# builds; an ad hoc signature changes every build and macOS drops the permission.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root/desktop/mac"
# The signing keychain from setup-signing-keychain.sh, if set up: lets shells without a GUI session sign.
secret="$HOME/.config/vozkey/signing-keychain-pass"
[ -f "$secret" ] && security unlock-keychain -p "$(cat "$secret")" vozkey-signing.keychain-db
log=$(mktemp)
xcodegen generate -q
xcodebuild -project VozKeyMac.xcodeproj -scheme VozKeyMac -configuration Release -derivedDataPath build \
  -destination "platform=macOS,arch=$(uname -m)" > "$log" 2>&1 || { grep -E "error:" "$log" | sort -u; echo "Log: $log"; exit 1; }
app=build/Build/Products/Release/VozKeyMac.app
codesign -dv "$app" 2>&1 | grep -q "^TeamIdentifier=[A-Z0-9]" ||
  echo "Aviso: firma ad hoc; macOS puede pedir otra vez el permiso de Accesibilidad (docs/device-signing.md)"
osascript -e 'quit app "VozKeyMac"' 2>/dev/null || true
while pgrep -x VozKeyMac > /dev/null; do sleep 0.5; done
rm -rf /Applications/VozKeyMac.app
cp -R "$app" /Applications/
open /Applications/VozKeyMac.app
echo "VozKeyMac abierta desde /Applications"

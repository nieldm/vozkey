#!/bin/sh
# Sends a local notification to a phone reached through RoamRun, by launching the Avisos helper app
# (tools/avisos-ios) in the background. It never touches VozKey, so a call in progress goes on.
# Usage: scripts/notify.sh <roamrun device> <message> [title]
#        scripts/notify.sh <roamrun device> --setup     install Avisos and open it to ask for permission
# Options before the device: --install rebuilds and reinstalls Avisos.
# Exit 0 when iOS reports the notice delivered; 1 otherwise, with the reason.
# The phone has to be unlocked: iOS refuses launches from the Mac while it is locked.
set -e
install=
[ "$1" = --install ] && { install=1; shift; }
name=${1:?"Uso: scripts/notify.sh [--install] <dispositivo de roamrun> <mensaje> [título] | --setup"}
message=${2:?"Falta el mensaje (o --setup)"}
title=${3:-VozKey}
bundle=com.nieldm.vozkey.avisos
root=$(cd "$(dirname "$0")/.." && pwd)
roamrun=${ROAMRUN:-$(command -v roamrun || echo /Applications/RoamRun.app/Contents/MacOS/RoamRun)}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

"$roamrun" up "$name" -d >/dev/null 2>&1 || true
if ! "$roamrun" status "$name" --wait 60 --json > "$work/status.json"; then
  "$roamrun" doctor "$name"; exit 1
fi
udid=$(jq -er '.[0].udid // empty' "$work/status.json")
jq -e '.[0].locked == false' "$work/status.json" >/dev/null || { echo "Desbloquea el iPhone: bloqueado no acepta el aviso"; exit 1; }

xcrun devicectl device info apps --device "$udid" --bundle-id "$bundle" --json-output "$work/apps.json" >/dev/null 2>&1 || true
if [ -n "$install" ] || ! jq -e '.result.apps | length > 0' "$work/apps.json" >/dev/null 2>&1; then
  echo "Instalando Avisos en ${name}…"
  secret="$HOME/.config/vozkey/signing-keychain-pass"
  [ -f "$secret" ] && security unlock-keychain -p "$(cat "$secret")" vozkey-signing.keychain-db
  cd "$root/tools/avisos-ios"
  xcodegen generate -q
  xcodebuild build -project Avisos.xcodeproj -scheme Avisos -destination "platform=iOS,id=$udid" \
    -derivedDataPath build -allowProvisioningUpdates -quiet
  xcrun devicectl device install app --device "$udid" build/Build/Products/Debug-iphoneos/Avisos.app >/dev/null
fi

if [ "$message" = --setup ]; then
  xcrun devicectl device process launch --terminate-existing --device "$udid" "$bundle" >/dev/null
  echo "Avisos está abierto en $name: toca Permitir para recibir avisos."
  exit 0
fi

id="aviso-$(date +%s)-$$"
xcrun devicectl device process launch --no-activate --terminate-existing --device "$udid" "$bundle" \
  -- -id "$id" -title "$title" -body "$message" >/dev/null
for _ in 1 2 3 4 5 6 7 8; do
  sleep 1
  xcrun devicectl device copy from --device "$udid" --domain-type appDataContainer --domain-identifier "$bundle" \
    --source Documents/ultimo-aviso.json --destination "$work/outcome.json" >/dev/null 2>&1 || continue
  [ "$(jq -r .id "$work/outcome.json")" = "$id" ] && break
done
[ "$(jq -r .id "$work/outcome.json" 2>/dev/null)" = "$id" ] || { echo "Avisos no respondió en 8 s"; exit 1; }
case $(jq -r .status "$work/outcome.json") in
  notDetermined) echo "Avisos aún no tiene permiso: scripts/notify.sh $name --setup"; exit 1 ;;
  denied) echo "Avisos tiene los avisos desactivados: Ajustes › Notificaciones › Avisos"; exit 1 ;;
esac
jq -e .delivered "$work/outcome.json" >/dev/null || { echo "iOS no entregó el aviso: $(jq -r '.error // .status' "$work/outcome.json")"; exit 1; }
echo "Aviso entregado en $name"

#!/bin/sh
# Sends a notice to the phone's Notification Center through RoamRun: opens vozkey://aviso in VozKey
# without bringing it to the front or restarting it, so a call in progress goes on.
# Usage: scripts/notify.sh <roamrun device> <message> [title]
#        scripts/notify.sh <roamrun device> --setup     opens VozKey to ask for permission, with a first notice
# Exit 0 when iOS reports the notice delivered; 1 otherwise, with the reason.
# The phone has to be unlocked: iOS refuses launches from the Mac while it is locked.
# Run from an Agente in hc, tapping the notice opens its chat: the address comes from HC_TERMINAL_ID,
# or from NOTIFY_AGENT (`t21`, `piepi/t3`).
set -e
name=${1:?"Uso: scripts/notify.sh <dispositivo de roamrun> <mensaje> [título] | --setup"}
message=${2:?"Falta el mensaje (o --setup)"}
title=${3:-VozKey}
agent=${NOTIFY_AGENT:-${HC_TERMINAL_ID:-}}
bundle=com.nieldm.vozkey
roamrun=${ROAMRUN:-$(command -v roamrun || echo /Applications/RoamRun.app/Contents/MacOS/RoamRun)}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

"$roamrun" up "$name" -d >/dev/null 2>&1 || true
if ! "$roamrun" status "$name" --wait 60 --json > "$work/status.json"; then
  "$roamrun" doctor "$name"; exit 1
fi
udid=$(jq -er '.[0].udid // empty' "$work/status.json")
jq -e '.[0].locked == false' "$work/status.json" >/dev/null || { echo "Desbloquea el iPhone: bloqueado no acepta el aviso"; exit 1; }

activate=--no-activate
if [ "$message" = --setup ]; then
  activate=--activate
  message="Los avisos del Mac llegan aquí."
fi
id="aviso-$(date +%s)-$$"
url=$(jq -rn --arg id "$id" --arg t "$title" --arg m "$message" --arg a "$agent" \
  '"vozkey://aviso?id=\($id|@uri)&titulo=\($t|@uri)&texto=\($m|@uri)" + (if $a == "" then "" else "&agente=\($a|@uri)" end)')
xcrun devicectl device process launch "$activate" --device "$udid" --payload-url "$url" "$bundle" >/dev/null
# With the permission prompt on screen the notice waits for the user's answer.
tries=8; [ "$activate" = --activate ] && tries=40
while [ "$tries" -gt 0 ]; do
  tries=$((tries - 1)); sleep 1
  xcrun devicectl device copy from --device "$udid" --domain-type appDataContainer --domain-identifier "$bundle" \
    --source Library/Caches/ultimo-aviso.json --destination "$work/outcome.json" >/dev/null 2>&1 || continue
  [ "$(jq -r .id "$work/outcome.json")" = "$id" ] && break
done
[ "$(jq -r .id "$work/outcome.json" 2>/dev/null)" = "$id" ] || { echo "VozKey no respondió al aviso"; exit 1; }
case $(jq -r .status "$work/outcome.json") in
  notDetermined) echo "VozKey aún no tiene permiso para avisos: scripts/notify.sh $name --setup"; exit 1 ;;
  denied) echo "VozKey tiene los avisos desactivados: Ajustes › Notificaciones › VozKey"; exit 1 ;;
esac
jq -e .delivered "$work/outcome.json" >/dev/null || { echo "iOS no entregó el aviso: $(jq -r '.error // .status' "$work/outcome.json")"; exit 1; }
echo "Aviso entregado en ${name}"

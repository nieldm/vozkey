#!/bin/sh
# Claude Code hook: tells the phone when an Agente finishes a long task or waits for a permission,
# through scripts/notify.sh. .claude/settings.json runs it on UserPromptSubmit, Stop and Notification.
# Off until VOZKEY_AVISO_DEVICE names the phone as RoamRun saved it (`OraclePro`).
#   VOZKEY_AVISO_MIN  seconds a task has to last for its end to be told (default 120; 0: every end)
#   VOZKEY_AVISO_RETRY  seconds to keep trying while the phone is locked (default 600)
#   ROAMRUN           the RoamRun binary, when `roamrun` is not on the PATH
# The notice is sent in the background, so the Agente does not wait for the phone; each attempt and
# its result go to ~/Library/Logs/VozKey/avisos.log.
device=${VOZKEY_AVISO_DEVICE:-}
[ -n "$device" ] || { cat >/dev/null; exit 0; }
command -v jq >/dev/null || exit 0
input=$(cat)
event=$(printf '%s' "$input" | jq -r '.hook_event_name // empty')
session=$(printf '%s' "$input" | jq -r '.session_id // "sin-sesion"')
project=$(basename "$(printf '%s' "$input" | jq -r '.cwd // empty')")
starts="${TMPDIR:-/tmp}/vozkey-avisos"
mkdir -p "$starts"

case $event in
  UserPromptSubmit)
    date +%s > "$starts/$session"; exit 0 ;;
  Stop)
    # Stop again after a Stop hook made it go on: the first one already counted.
    [ "$(printf '%s' "$input" | jq -r '.stop_hook_active // false')" = true ] && exit 0
    [ -f "$starts/$session" ] || exit 0
    elapsed=$(( $(date +%s) - $(cat "$starts/$session") ))
    rm -f "$starts/$session"
    [ "$elapsed" -ge "${VOZKEY_AVISO_MIN:-120}" ] || exit 0
    minutes=$(( (elapsed + 30) / 60 ))
    if [ "$minutes" -ge 1 ]; then message="Terminó la tarea en $minutes min"; else message="Terminó la tarea"; fi ;;
  Notification)
    [ "$(printf '%s' "$input" | jq -r '.notification_type // "permission_prompt"')" = permission_prompt ] || exit 0
    message="Espera tu permiso para seguir" ;;
  *) exit 0 ;;
esac

log="$HOME/Library/Logs/VozKey/avisos.log"
mkdir -p "$(dirname "$log")"
notify="$(dirname "$0")/notify.sh"
title=${project:-VozKey}
(
  echo "$(date '+%F %T') $title: $message"
  # A locked phone refuses the notice: try again each 30 s until it is unlocked, for VOZKEY_AVISO_RETRY seconds.
  deadline=$(( $(date +%s) + ${VOZKEY_AVISO_RETRY:-600} ))
  while :; do
    result=$("$notify" "$device" "$message" "$title" 2>&1); status=$?
    echo "  $result (exit $status)"
    case $result in Desbloquea*) [ "$(date +%s)" -lt "$deadline" ] && { sleep 30; continue; } ;; esac
    break
  done
) >> "$log" 2>&1 < /dev/null &
exit 0

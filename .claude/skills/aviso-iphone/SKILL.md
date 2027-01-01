---
name: aviso-iphone
description: Notify the user on their iPhone with a local notification sent from this Mac through RoamRun. Use when the user asks for a notice on the phone ("avísame al iPhone", "mándame una notificación"), or asked earlier to be told on the phone when a task finishes or needs them.
---

# Aviso al iPhone

`scripts/notify.sh <device> "<message>" [title]` opens a `vozkey://aviso` link in VozKey without bringing it to the front or restarting it; VozKey posts the notice and reports back, and a call the user is having through it goes on. Sent from an Agente in hc, tapping the notice opens that Agente's chat (the script reads `HC_TERMINAL_ID`).

- **Device**: the name RoamRun saved for the phone (`roamrun devices` lists them). If `roamrun` is not on the PATH, set `ROAMRUN` to the binary inside RoamRun.app.
- **Message**: one sentence in Spanish with the conclusion first ("Tests en verde: rama lista para mergear"). The title defaults to VozKey; give the project or task instead when several are running. Notices show on the lock screen, so keep secrets and personal data out.
- **Done** when the script exits 0 and prints "Aviso entregado": iOS confirmed the notice is in Notification Center. Exit 1 prints the reason; act on it:
  - "aún no tiene permiso": run `scripts/notify.sh <device> --setup`, which brings VozKey to the front, and ask the user to tap Permitir on the phone.
  - "Desbloquea el iPhone": iOS refuses launches from the Mac while the phone is locked. Tell the user in your reply; trying again only helps once they unlock.
  - "VozKey no respondió": the installed VozKey predates `vozkey://aviso`; `scripts/device-run.sh <device>` installs the current one, and that restarts VozKey, ending a call: ask first.

## Automatic notices from every Agente

`.claude/settings.json` runs `scripts/notify-hook.sh` on Claude Code's UserPromptSubmit, Stop and Notification hooks: a task that lasted `VOZKEY_AVISO_MIN` seconds (default 120) ends with "Terminó la tarea en N min", and a permission prompt sends "Espera tu permiso para seguir", titled with the project folder. It is off until `VOZKEY_AVISO_DEVICE` is set, for example in the `env` of `.claude/settings.local.json` together with `ROAMRUN`. It sends in the background, retries every 30 s while the phone is locked (`VOZKEY_AVISO_RETRY`, default 600 s), and logs each attempt to `~/Library/Logs/VozKey/avisos.log`: read that log when a notice did not arrive.

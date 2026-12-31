---
name: aviso-iphone
description: Notify the user on their iPhone with a local notification sent from this Mac through RoamRun. Use when the user asks for a notice on the phone ("avísame al iPhone", "mándame una notificación"), or asked earlier to be told on the phone when a task finishes or needs them.
---

# Aviso al iPhone

`scripts/notify.sh <device> "<message>" [title]` launches the Avisos helper app (`tools/avisos-ios`) in the background on the phone; it posts the notice and reports back. VozKey is left alone, so a call the user is having through it goes on.

- **Device**: the name RoamRun saved for the phone (`roamrun devices` lists them). If `roamrun` is not on the PATH, set `ROAMRUN` to the binary inside RoamRun.app.
- **Message**: one sentence in Spanish with the conclusion first ("Tests en verde: rama lista para mergear"). The title defaults to VozKey; give the project or task instead when several are running. Notices show on the lock screen, so keep secrets and personal data out.
- **Done** when the script exits 0 and prints "Aviso entregado": iOS confirmed the notice is in Notification Center. Exit 1 prints the reason; act on it:
  - "aún no tiene permiso": run `scripts/notify.sh <device> --setup` and ask the user to tap Permitir on the phone, then send again.
  - "Desbloquea el iPhone": iOS refuses launches from the Mac while the phone is locked. Tell the user in your reply; trying again only helps once they unlock.
  - A build or signing error: Avisos is built on first use; signing a new app needs an Apple account signed in to Xcode (Settings › Accounts). That is the user's to do.
- `--install` before the device rebuilds and reinstalls Avisos after `tools/avisos-ios` changes.

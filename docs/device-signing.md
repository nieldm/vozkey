# Signing phone builds from Herdr.app

## Symptom

`scripts/device-run.sh` (or any `xcodebuild` for a device) fails at the signing step:

```
errSecInternalComponent
Command CodeSign failed with a nonzero exit code
```

The same build works from Xcode, Terminal.app and the Herdr TUI.

## Cause

Herdr.app starts each pane's `herdr-core hold` through launchd, so every pane runs in launchd's
`Background` session. The login keychain needs a GUI (`Aqua`) session to hand its private keys
to `codesign`, so signing fails there. The Herdr TUI is not affected: its server starts from a
terminal and inherits the GUI session.

Check from a shell:

```
launchctl managername   # "Background" in a Herdr.app pane, "Aqua" in Terminal.app
```

These do not fix it: unlocking the login keychain, `security set-key-partition-list` on the
login keychain, and `herdr server stop` (which only restarts the TUI server).

## Fix

Keep the development identity in a keychain of its own. A keychain unlocked by password works
from any session; CI machines sign the same way.

One-time setup:

1. In Keychain Access, under the login keychain and *My Certificates*, export
   "Apple Development: …" (with its private key) as a `.p12` with a password.
2. In Terminal.app, run `scripts/setup-signing-keychain.sh path/to/file.p12`. It creates
   `vozkey-signing.keychain-db`, saves its random password in
   `~/.config/vozkey/signing-keychain-pass` (mode 600), imports the identity for `codesign`, and
   adds the keychain to the search list. It ends by listing "1 valid identities found".
3. Delete the `.p12`.

From then on `scripts/device-run.sh` unlocks that keychain before building. Without the
keychain it skips that step.

Run the setup again when the development certificate is renewed or replaced.

The password file only opens a keychain that holds the development certificate, which signs
apps for your own devices.

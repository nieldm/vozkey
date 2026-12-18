# VozKey

iOS app layers and rules: `ios-app/ARCHITECTURE.md`. Board protocol: `docs/protocol.md`. Vocabulary: `GLOSSARY.md`.

Verify iOS changes with the scripts, not hand-built xcodebuild commands:
- `scripts/test.sh [Suite | Suite/test]`: unit tests; runs xcodegen first.
- `scripts/lint.sh`: SwiftLint and the layer check.
- `scripts/ui-test.sh [maestro/flow.yaml]`: Maestro flows on the simulator.
- `scripts/mac-test.sh [Suite | Suite/test]`: unit tests of the Mac app.
- `scripts/mac-run.sh`: build the Mac app, replace it in /Applications and relaunch it.
- `scripts/device-run.sh <roamrun device>`: build, install and screenshot on a phone. Signing from a shell without a GUI session (Herdr.app panes) needs `scripts/setup-signing-keychain.sh` once; see `docs/device-signing.md`.

The pre-push hook in `.githooks` runs lint and tests; enable it once with `git config core.hooksPath .githooks`.

## Shipping
Work on a branch and merge it into `main` locally, then push `main`; no pull requests.
Merge and push without asking when every check that applies is green:
- `scripts/lint.sh` and `scripts/test.sh`, plus `scripts/mac-test.sh` when `desktop/mac` changed (the pre-push hook runs them);
- `scripts/ui-test.sh` when screens or navigation changed;
- `scripts/device-run.sh` when the change depends on the phone (audio, Bluetooth, models, signing), and `scripts/mac-run.sh` when the user has to try a Mac change.
Ask first when a check cannot run, when the user still has to try something on the phone, or when the change deletes data or rewrites history.

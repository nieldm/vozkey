#!/bin/sh
# One-time setup (see docs/device-signing.md): a keychain of its own for signing builds for the phone. The login keychain needs a GUI
# session, which Herdr.app panes lack (launchd Background session); this keychain is unlocked with a
# password kept in ~/.config/vozkey, so device-run.sh can sign from any shell.
# Usage, from Terminal.app: scripts/setup-signing-keychain.sh ~/Desktop/vozkey-signing.p12
set -e
p12=${1:?"Uso: scripts/setup-signing-keychain.sh <certificado.p12>"}
keychain=vozkey-signing.keychain-db
secret="$HOME/.config/vozkey/signing-keychain-pass"

printf "Contraseña del .p12: "; stty -echo; read -r p12pass; stty echo; echo
mkdir -p "$(dirname "$secret")"
[ -f "$secret" ] || { openssl rand -base64 24 > "$secret"; chmod 600 "$secret"; }
pass=$(cat "$secret")

security delete-keychain "$keychain" 2>/dev/null || true
security create-keychain -p "$pass" "$keychain"
security set-keychain-settings "$keychain"          # no auto-lock
security unlock-keychain -p "$pass" "$keychain"
security import "$p12" -k "$keychain" -P "$p12pass" -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$keychain" >/dev/null
# Keep the existing keychains in the search list and add this one.
existing=$(security list-keychains -d user | tr -d '"' | grep -v "$keychain")
security list-keychains -d user -s "$keychain" $existing
security find-identity -v -p codesigning "$keychain"
echo "Listo. Ya puedes borrar $p12"

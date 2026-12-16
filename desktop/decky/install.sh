#!/bin/sh
# Builds the plugin and copies it to the Deck's Decky plugins folder over SSH.
# Usage: desktop/decky/install.sh [deck-host]   (default: steamdeck)
set -e
here=$(cd "$(dirname "$0")" && pwd)
host=${1:-steamdeck}
(cd "$here" && npm run build --silent)
stage=$(mktemp -d)/VozKey
mkdir -p "$stage/dist"
cp "$here/plugin.json" "$here/package.json" "$here/main.py" "$stage/"
cp "$here/dist/index.js" "$stage/dist/"
ssh "deck@$host" 'rm -rf ~/vozkey-plugin && mkdir -p ~/vozkey-plugin'
scp -rq "$stage/." "deck@$host:vozkey-plugin/"
ssh -t "deck@$host" 'sudo rm -rf ~/homebrew/plugins/VozKey && sudo cp -r ~/vozkey-plugin ~/homebrew/plugins/VozKey && sudo systemctl restart plugin_loader'
echo "Instalado en $host. Abre el menú ··· → VozKey."

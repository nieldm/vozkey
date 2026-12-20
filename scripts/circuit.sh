#!/bin/sh
# Render docs/hardware/*.yml to SVG with WireViz (brew install graphviz; pip install wireviz).
set -e
cd "$(dirname "$0")/../docs/hardware"
WIREVIZ="${WIREVIZ:-$(command -v wireviz || echo "$HOME/.venvs/wireviz/bin/wireviz")}"
for f in *.yml; do "$WIREVIZ" -f s "$f"; done

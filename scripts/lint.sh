#!/bin/sh
# Architecture and style checks for the iOS app: SwiftLint (ios-app/.swiftlint.yml), then the
# layer check. Fails on a SwiftLint error or a new layer violation; warnings are listed as debt.
# Usage: scripts/lint.sh
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root/ios-app"
swiftlint lint --quiet
"$root/scripts/arch-check.sh"

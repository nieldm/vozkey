#!/bin/sh
# Runs the Mac app's unit tests (desktop/mac) and prints only failures and the summary.
# Usage: scripts/mac-test.sh [Suite | Suite/test]
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root/desktop/mac"
filter=$1
case "$filter" in */*\(*) ;; */*) filter="$filter()" ;; esac
only="VozKeyMacTests${filter:+/$filter}"
log=$(mktemp)
xcodegen generate -q
set +e
xcodebuild test -project VozKeyMac.xcodeproj -scheme VozKeyMac -only-testing:"$only" \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build-test > "$log" 2>&1
code=$?
set -e
grep -E "error:|✘" "$log" | sort -u
summary=$(grep -E "Test run with [0-9]+ tests?" "$log" | tail -1)
echo "${summary:-No se ejecutó ningún test. Log completo: $log}"
case "$summary" in
  *"with 0 test"*|"") echo "Ningún test coincide con «${1:-todos}»"; exit 1 ;;
esac
exit $code

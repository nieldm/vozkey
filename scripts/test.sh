#!/bin/sh
# Runs the iOS unit tests (Swift Testing) on the simulator and prints only failures and the summary.
# Usage: scripts/test.sh                      every test
#        scripts/test.sh PostProcessorTests   one suite
#        scripts/test.sh CommandRunnerTests/pararSendsNothingHeardAfterIt   one test
# Fails when a test fails or when the filter matches no test.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root/ios-app"
filter=$1
# A single test needs its parentheses: Suite/test → Suite/test().
case "$filter" in */*\(*) ;; */*) filter="$filter()" ;; esac
only="VozKeyTests${filter:+/$filter}"
device=${VOZKEY_SIMULATOR:-iPhone 17}
log=$(mktemp)
"$root/scripts/build-onnxruntime.sh"
xcodegen generate -q
set +e
xcodebuild test -project VozKey.xcodeproj -scheme VozKey -only-testing:"$only" \
  -destination "platform=iOS Simulator,name=$device" -derivedDataPath build-sim > "$log" 2>&1
code=$?
set -e
grep -E "error:|✘" "$log" | sort -u
summary=$(grep -E "Test run with [0-9]+ tests?" "$log" | tail -1)
echo "${summary:-No se ejecutó ningún test. Log completo: $log}"
case "$summary" in
  *"with 0 test"*|"") echo "Ningún test coincide con «${1:-todos}»"; exit 1 ;;
esac
exit $code

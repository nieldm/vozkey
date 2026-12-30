#!/bin/sh
# Measures the Kitten voice on a phone reached through RoamRun: device-run.sh builds and installs the Debug app,
# then each run relaunches it with -VozKeyKittenBench (muted), waits for Documents/kitten-bench.json, copies it to
# ~/Library/Caches/vozkey/kitten-bench/<time>.json and prints it against the targets. Keep the iPhone unlocked.
# Usage: scripts/kitten-bench.sh <roamrun device> [runs]
#        scripts/kitten-bench.sh --simulator [runs]   on $VOZKEY_SIMULATOR_ID, or the first booted simulator
set -e
target=${1:?"Uso: scripts/kitten-bench.sh <dispositivo de roamrun> | --simulator [veces]"}
runs=${2:-1}
root=$(cd "$(dirname "$0")/.." && pwd)
out="$HOME/Library/Caches/vozkey/kitten-bench"
bundle=com.nieldm.vozkey
mkdir -p "$out"
tmp=$(mktemp -d)

if [ "$target" = --simulator ]; then
  sim=${VOZKEY_SIMULATOR_ID:-$(xcrun simctl list devices booted | grep -oE '[0-9A-F-]{36}' | head -1)}
  [ -n "$sim" ] || { echo "Arranca un simulador primero"; exit 1; }
  cd "$root/ios-app"
  "$root/scripts/build-onnxruntime.sh"
  xcodegen generate -q
  xcodebuild build -project VozKey.xcodeproj -scheme VozKey -destination "id=$sim" -derivedDataPath build-sim -quiet
  xcrun simctl install "$sim" build-sim/Build/Products/Debug-iphonesimulator/VozKey.app
  launch() { xcrun simctl launch --terminate-running-process "$sim" "$bundle" "$@" >/dev/null; }
  fetch() {
    container=$(xcrun simctl get_app_container "$sim" "$bundle" data)
    cp "$container/Documents/kitten-bench.json" "$1" 2>/dev/null
  }
else
  # Its checks fail first when the phone is unreachable or locked.
  "$root/scripts/device-run.sh" "$target" "$tmp/launch.png"
  udid=$(roamrun status "$target" --json | jq -er '.[0].udid')
  # Right after device-run.sh opened the app, CoreDevice may not find the process it relaunched (error 10004): once more.
  launch() {
    xcrun devicectl device process launch --terminate-existing --device "$udid" -- "$bundle" "$@" >/dev/null ||
      { sleep 3; xcrun devicectl device process launch --terminate-existing --device "$udid" -- "$bundle" "$@" >/dev/null; }
  }
  fetch() {
    xcrun devicectl device copy from --device "$udid" --domain-type appDataContainer --domain-identifier "$bundle" \
      --source Documents/kitten-bench.json --destination "$1" >/dev/null 2>&1
  }
fi

table() {
  jq -r '
    def r(n): (. * pow(10; n) | round) / pow(10; n);
    def ok(c): if c then "sí" else "NO" end;
    "\(.device.model) · iOS \(.device.systemVersion)\(if .device.simulator then " · SIMULADOR, no el iPhone" else "" end) · \(.device.build) · térmico \(.device.thermalStart)→\(.device.thermalEnd) · bajo consumo \(.device.lowPowerMode) · hilos al cargar ORT +\(.device.threadsAddedByLoad)",
    "",
    "                    medido                       objetivo  cumple",
    "Primer audio precargado \(.firstAudio.preloadedMs | r(0)) ms                 < 300 ms  \(ok(.firstAudio.preloadedMs < 300))",
    "                    al abrir la app con Kitten elegido; sin precarga \(.firstAudio.coldMs | r(0)) ms (cargar el modelo solo: \(.firstAudio.loadMs | r(0)) ms)",
    "Primer audio tibio  máx \(.firstAudio.warm.max | r(0)) ms                 < 300 ms  \(ok(.firstAudio.warm.max < 300))",
    "                    p50 \(.firstAudio.warm.median | r(0)) · p90 \(.firstAudio.warm.p90 | r(0)) ms en \(.firstAudio.warmRuns) veces; de ellos, síntesis p50 \(.firstAudio.synthesisOfSentences.median | r(0)) ms",
    "RTF                 máx \(.rtf.stats.max | r(3))                   < 0.5     \(ok(.rtf.stats.max < 0.5))",
    "                    p50 \(.rtf.stats.median | r(3)) · p90 \(.rtf.stats.p90 | r(3)) en \(.rtf.cases | length) casos × \(.rtf.rounds) rondas",
    "Memoria extra       \(.memory.extraMB | r(0)) MB                     < 250 MB  \(ok(.memory.extraMB < 250))",
    "                    \(.memory.beforeLoadMB | r(0)) → cargado \(.memory.afterLoadMB | r(0)) → pico hablando frase a frase \(.memory.peakSpeakingMB | r(0)) → liberado \(.memory.afterReleaseMB | r(0)) MB",
    "                    con textos enteros de golpe, como nunca hace la app: pico \(.memory.peakDuringCorpusMB | r(0)) MB (en \(.rtf.cases | max_by(.peakMB) | .id))",
    "Huecos              \(.gaps.count)                          0         \(ok(.gaps.count == 0))",
    "                    peor \(.gaps.worstMs | r(0)) ms; margen mínimo \([.gaps.texts[].minSlackMs] | min | r(0)) ms en \(.gaps.texts | length) textos",
    "Sin conexión        no medido aquí: la síntesis no usa la red (red durante la prueba: \(.device.network))",
    "Voz del sistema     speak→didStart: frío \(.systemVoice.coldMs | r(0)) ms · p50 \(.systemVoice.warm.median | r(0)) · p90 \(.systemVoice.warm.p90 | r(0)) · máx \(.systemVoice.warm.max | r(0)) ms seguidas; con 1,5 s de pausa p50 \(.systemVoice.spaced.median | r(0)) · máx \(.systemVoice.spaced.max | r(0)) ms",
    "Latencia de salida   +\(.device.outputLatencyMs | r(1)) ms hasta oírse (no incluida arriba)"
  ' "$1"
}

run=1
while [ "$run" -le "$runs" ]; do
  id=$(uuidgen)
  launch -VozKeyKittenBench -VozKeyMuted -VozKeyKittenBenchRun "$id"
  result="$tmp/kitten-bench.json"
  rm -f "$result"
  # Up to 15 min: the first run may download the model.
  tries=0
  until fetch "$result" && [ "$(jq -r '.runID // empty' "$result" 2>/dev/null)" = "$id" ]; do
    tries=$((tries + 1))
    [ "$tries" -le 180 ] || { echo "El iPhone no escribió kitten-bench.json en 15 min"; exit 1; }
    sleep 5
  done
  if jq -e '.error' "$result" >/dev/null; then echo "La prueba falló: $(jq -r .error "$result")"; exit 1; fi
  saved="$out/$(date +%Y%m%d-%H%M%S).json"
  cp "$result" "$saved"
  echo "== Vez $run de $runs · $saved"
  table "$saved"
  echo
  run=$((run + 1))
done

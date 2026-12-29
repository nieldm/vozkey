#!/bin/sh
# Builds ONNX Runtime for iOS from Microsoft's tag: a static xcframework (iPhone arm64, simulator
# arm64), CPU only, without telemetry, with only the operators of scripts/onnxruntime/kitten.ops.config,
# in ~/Library/Caches/vozkey/onnxruntime/<version>/, linked at ios-app/Vendor/onnxruntime.xcframework.
# Does nothing but the link when the xcframework there was built from the same settings and operators.
# Deletes the source and build trees (~2 GB) when it succeeds; after a failure it keeps them, and the
# next run picks them up.
# Usage: scripts/build-onnxruntime.sh
set -e
version=1.32.0
root=$(cd "$(dirname "$0")/.." && pwd)
here=$root/scripts/onnxruntime
settings=$here/ios-build-settings.json
config=$here/kitten.ops.config
cache=$HOME/Library/Caches/vozkey
out=$cache/onnxruntime/$version
work=$cache/onnxruntime/work-$version
src=$work/src
link=$root/ios-app/Vendor/onnxruntime.xcframework
# The python3 on PATH may be any virtualenv; ONNX Runtime's scripts run on their own 3.12.
python="uv run -q --no-project --managed-python --python 3.12"

clone() {
  [ -d "$src" ] || git clone -q -c advice.detachedHead=false --depth 1 --branch "v$version" \
    --recurse-submodules --shallow-submodules https://github.com/microsoft/onnxruntime.git "$src"
}

# The Spanish model at the revision the app downloads (KittenVoiceModel), for the operators and for the tests.
revision=0843ae614780b04e4260c91b601e374c4b81250d
model=$cache/kitten-model/kitten_tts_2_nano_es.onnx
for file in kitten_tts_2_nano_es.onnx voices_es.npz vocab.json; do
  [ -f "$cache/kitten-model/$file" ] || curl -fsSL --create-dirs -o "$cache/kitten-model/$file" \
    "https://huggingface.co/KittenML/kitten-tts-2-nano/resolve/$revision/$file"
done

if [ ! -f "$config" ]; then
  clone
  $python --with "onnxruntime==$version" --with onnx python -I "$here/make-ops-config.py" "$src" "$config" "$model"
fi

inputs=$(cat "$settings" "$config" | shasum | cut -d' ' -f1)
if [ "$(cat "$out/inputs.sha" 2>/dev/null)" != "$inputs" ]; then
  free=$(df -g "$HOME" | awk 'NR == 2 { print $4 }')
  [ "$free" -ge 5 ] || { echo "Compilar ONNX Runtime necesita 5 GB libres; hay $free GB"; exit 1; }
  clone
  start=$(date +%s)
  $python --with flatbuffers python "$src/tools/ci_build/github/apple/build_apple_framework.py" \
    --build_dir "$work/build" --config Release --include_ops_by_config "$config" "$settings"

  # A module map, so Swift imports the C API with `import onnxruntime`.
  built=$work/build/framework_out/onnxruntime.xcframework
  for framework in "$built"/*/onnxruntime.framework; do
    mkdir -p "$framework/Modules"
    printf 'framework module onnxruntime {\n  header "onnxruntime_c_api.h"\n  export *\n}\n' \
      > "$framework/Modules/module.modulemap"
  done
  rm -rf "$out"
  mkdir -p "$out"
  mv "$built" "$out/"
  echo "$inputs" > "$out/inputs.sha"
  rm -rf "$work"
  echo "ONNX Runtime $version: $(( ($(date +%s) - start) / 60 )) min, en $out"
fi

mkdir -p "$(dirname "$link")"
ln -sfn "$out/onnxruntime.xcframework" "$link"

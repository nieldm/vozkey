"""Reference data for VozKey's Swift port of Kitten TTS 2 nano in Spanish.

For each line of corpus-es.tsv, kittenml (which phonemizes with espeak-ng) gives the phoneme chunks, the
model's input ids, the voice pack row, the ONNX durations and the length of the audio. The Swift G2P and
ONNX path are tested against ios-app/VozKeyTests/KittenSpanishReference.json. Each case's audio goes to
~/Library/Caches/vozkey/kitten-reference/<id>.wav, outside the repo, for listening.

Run from the repo root, with the uv project that has kittenml 0.9.9 installed:

    uv run --project ~/Projects/kitten-tts python scripts/kitten/reference.py

The model files come from a pinned Hugging Face revision, so a rerun writes a byte-identical JSON.
"""
import csv
import importlib.metadata
import json
from pathlib import Path

import numpy as np
import onnxruntime
import soundfile
from huggingface_hub import snapshot_download
from kittenml import KittenTTS
from phonemizer.backend.espeak.wrapper import EspeakWrapper

REPO = "KittenML/kitten-tts-2-nano"
REVISION = "0843ae614780b04e4260c91b601e374c4b81250d"
LANGUAGE = "es"
VOICE = "sofia"
SPEED = 1.0

ROOT = Path(__file__).resolve().parents[2]
CORPUS = ROOT / "scripts/kitten/corpus-es.tsv"
OUTPUT = ROOT / "ios-app/VozKeyTests/KittenSpanishReference.json"
WAVS = Path.home() / "Library/Caches/vozkey/kitten-reference"


def read_corpus():
    with CORPUS.open(encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE))


def case(model, key, line):
    chunks, report = model.frontend(line["text"], LANGUAGE)
    pack = model._pack(LANGUAGE, key)
    out = []
    for phonemes in chunks:
        tokens = model._tokens(phonemes)
        row = min(len(tokens) - 1, pack.shape[0] - 1)
        _, durations = model._run(LANGUAGE, tokens, pack[row][None], SPEED)
        out.append({"phonemes": phonemes, "input_ids": tokens, "style_row": row,
                    "durations": [int(d) for d in np.asarray(durations).reshape(-1)]})
    audio = model.generate(line["text"], voice=VOICE, language=LANGUAGE, speed=SPEED)
    soundfile.write(WAVS / f"{line['id']}.wav", audio, model.sample_rate, subtype="FLOAT")
    return {"id": line["id"], "kind": line["kind"], "text": line["text"], "chunks": out,
            "dropped": sorted(report.dropped), "samples": int(len(audio))}


def main():
    local = snapshot_download(REPO, revision=REVISION, allow_patterns=[
        "config.json", "vocab.json", f"kitten_tts_2_nano_{LANGUAGE}.onnx", f"voices_{LANGUAGE}.npz"])
    model = KittenTTS(local)
    model.threads = 1       # read when the ONNX session opens: one thread sums floats the same way every run
    lang, key = model.resolve_voice(VOICE, LANGUAGE)
    assert lang == LANGUAGE
    WAVS.mkdir(parents=True, exist_ok=True)
    cases = [case(model, key, line) for line in read_corpus()]     # loads espeak-ng, read just below
    reference = {
        "model": REPO, "revision": REVISION, "language": LANGUAGE,
        "phonemizer": model.config.get("phonemizer", "v1"),
        "espeak_ng": ".".join(map(str, EspeakWrapper().version))
                     + f" (espeakng-loader {importlib.metadata.version('espeakng-loader')})",
        "kittenml": importlib.metadata.version("kittenml"), "onnxruntime": onnxruntime.__version__,
        "voice": VOICE, "speed": SPEED, "sample_rate": model.sample_rate,
        "cases": cases,
    }
    OUTPUT.write_text(json.dumps(reference, ensure_ascii=False, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    print(f"{OUTPUT.relative_to(ROOT)}: {len(reference['cases'])} cases; wavs in {WAVS}")


if __name__ == "__main__":
    main()

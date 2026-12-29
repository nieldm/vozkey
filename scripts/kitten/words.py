"""Phonemes of a few thousand Spanish inputs, as kittenml (espeak-ng) gives them, to check VozKey's Swift G2P.

The inputs carry no license problem: the app's own Spanish strings (string catalog, spoken literals, the
Agente names), the words in words-es.txt, and numbers, times, decimals, percentages and years made here. It
writes ios-app/VozKeyTests/KittenSpanishWords.json and copies the pinned vocab.json next to it as
KittenVocab.json. No ONNX, no audio. Run from the repo root, like reference.py:

    uv run --project ~/Projects/kitten-tts python scripts/kitten/words.py

A rerun writes byte-identical files: the inputs are sorted or seeded and the model revision is pinned.
"""
import importlib.metadata
import json
import random
import re
import shutil
import sys
from pathlib import Path

from huggingface_hub import snapshot_download
from kittenml.kittentts2_tiny.frontend import Frontend
from phonemizer.backend.espeak.wrapper import EspeakWrapper

sys.dont_write_bytecode = True     # importing reference.py leaves no __pycache__ in the repo
from reference import LANGUAGE, REPO, REVISION, ROOT  # noqa: E402

APP = ROOT / "ios-app"
WORDS = ROOT / "scripts/kitten/words-es.txt"
OUTPUT = APP / "VozKeyTests/KittenSpanishWords.json"
VOCAB = APP / "VozKeyTests/KittenVocab.json"
SPOKEN = ["VozKey/Dictation/Speaker.swift", "VozKey/Dictation/Ayudante.swift", "VozKey/Dictation/Ayudante+Tools.swift",
          "VozKey/Dictation/AyudanteCall.swift", "VozKey/Dictation/AyudanteRun.swift",
          "VozKey/Dictation/AyudanteToolbox.swift", "VozKey/Plugins/SpokenReplyPlugin.swift",
          "VozKey/Plugins/Hc/HcSpeech.swift", "VozKey/Plugins/Hc/HcPlugin.swift",
          "VozKey/Plugins/Hc/HcPlugin+Call.swift", "VozKey/Plugins/Hc/HcPlugin+Create.swift"]
PLACEHOLDER = re.compile(r"%(?:\d+\$)?(?:@|lld|ld|d|f|\.\d+f)|\\\([^)]*\)|\n|(?<=[.!?…])\s+")
SPANISH = re.compile(r"[áéíóúñ¿¡«]|\b(?:el|la|los|las|de|que|no|en|un|una|se|lo|por|con|para|hay|ya)\b", re.I)
CODE = re.compile(r"[\\#^$\[\]{}<>=_/|*]|\.\w|^\W*$")


def pieces(text):
    """The parts of a string between its placeholders, line breaks and sentence ends, trimmed."""
    return [p.strip() for p in PLACEHOLDER.split(text) if p.strip()]


def catalog():
    out = []
    for path in sorted(APP.glob("**/*.xcstrings")):
        strings = json.loads(path.read_text(encoding="utf-8"))["strings"]
        for key, entry in strings.items():
            unit = entry.get("localizations", {}).get("es", {}).get("stringUnit", {})
            out += pieces(unit.get("value", key))
    return out


def spoken():
    out = []
    for name in SPOKEN:
        for literal in re.findall(r'"((?:[^"\\\n]|\\.)*)"', (APP / name).read_text(encoding="utf-8")):
            out += [p for p in pieces(literal) if SPANISH.search(p) and not CODE.search(p)]
    return out


def agent_names():
    source = (APP / "VozKey/Plugins/Hc/HcNewAgent.swift").read_text(encoding="utf-8")
    return re.findall(r'"([^"]+)"', re.search(r"static let names = \[(.*?)\]", source, re.S).group(1))


def hand_written():
    out = []
    for line in WORDS.read_text(encoding="utf-8").splitlines():
        if line.strip() and not line.startswith("#"):
            out += [p.strip() for p in line.split(" | ")] if " | " in line else line.split()
    return out


def numbers():
    rng = random.Random(2026)
    picked = set(range(131)) | {200, 300, 400, 500, 555, 600, 700, 777, 800, 900, 999, 1000, 1001, 1010, 1100,
                                1500, 2000, 2001, 10000, 21000, 100000, 101000, 1000000, 1000001, 2000000}
    while len(picked) < 131 + 25 + 300:
        picked.add(int(10 ** rng.uniform(2.1, 6.3)))
    nums = [str(n) for n in sorted(picked) if n <= 2_000_000]
    years = [str(y) for y in range(1900, 2101)]
    times = sorted({f"{h}:{m:02d}" for h in range(24) for m in (0, 5, 15, 30, 45)}
                   | {f"{rng.randrange(24)}:{rng.randrange(60):02d}" for _ in range(40)})
    times += ["Son las 7:20", "a las 13:45", "Es la 1:00", "las 08:15"]
    decimals = [f"{rng.randrange(100)}{rng.choice(',.')}{rng.randrange(1, 100)}" for _ in range(60)]
    decimals += ["0,5", "1,05", "3,14", "2.5", "1.000", "2.500", "10.000", "1.000.000", "1,000"]
    percents = [f"{rng.randrange(101)}{rng.choice(['%', ' %'])}" for _ in range(30)]
    percents += ["3,5 %", "0,1%", "12,75 %", "100%", "50 por ciento"]
    return ([("numero", t) for t in nums] + [("anio", t) for t in years] + [("hora", t) for t in times]
            + [("decimal", t) for t in decimals] + [("porcentaje", t) for t in percents])


def main():
    local = Path(snapshot_download(REPO, revision=REVISION, allow_patterns=["config.json", "vocab.json"]))
    vocab = json.loads((local / "vocab.json").read_text(encoding="utf-8"))
    frontend = Frontend(json.loads((local / "config.json").read_text())["phonemizer"], vocab, None)
    inputs = ([("catalogo", t) for t in catalog()] + [("hablado", t) for t in spoken()]
              + [("agente", t) for t in agent_names()] + [("palabra", t) for t in hand_written()] + numbers())
    seen, entries = set(), []
    for kind, text in inputs:
        if text in seen:
            continue
        seen.add(text)
        chunks, _ = frontend(text, LANGUAGE)
        assert len(chunks) <= 1, text
        entries.append([kind, text, chunks[0] if chunks else ""])
    body = ",\n".join(json.dumps(e, ensure_ascii=False) for e in entries)
    header = {"model": REPO, "revision": REVISION, "language": LANGUAGE,
              "espeak_ng": ".".join(map(str, EspeakWrapper().version))
                           + f" (espeakng-loader {importlib.metadata.version('espeakng-loader')})",
              "kittenml": importlib.metadata.version("kittenml"),
              "entries": "[kind, text, phonemes]"}
    head = json.dumps(header, ensure_ascii=False, sort_keys=True)[:-1]
    OUTPUT.write_text(f'{head}, "cases": [\n{body}\n]}}\n', encoding="utf-8")
    shutil.copyfile(local / "vocab.json", VOCAB)
    print(f"{OUTPUT.relative_to(ROOT)}: {len(entries)} entries, {OUTPUT.stat().st_size // 1024} kB")


if __name__ == "__main__":
    main()

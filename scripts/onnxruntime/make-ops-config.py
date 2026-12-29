"""Writes the operator config of the reduced ONNX Runtime build.

The config lists every operator the models use, as they are and after ONNX Runtime's graph
optimizations (which fuse nodes into com.microsoft operators), so a session with the default
optimization level finds a kernel for each node.

Usage: uv run --python 3.12 --with onnxruntime==1.32.0 --with onnx \
         make-ops-config.py <ort source> <config out> <model.onnx>...
"""

import pathlib
import subprocess
import sys
import tempfile

import onnxruntime as ort


def optimized_copy(model: pathlib.Path, level, out: pathlib.Path) -> pathlib.Path:
    options = ort.SessionOptions()
    options.graph_optimization_level = level
    options.optimized_model_filepath = str(out)
    ort.InferenceSession(str(model), options, providers=["CPUExecutionProvider"])
    return out


def main() -> None:
    source, config, *models = map(pathlib.Path, sys.argv[1:])
    with tempfile.TemporaryDirectory() as tmp:
        folder = pathlib.Path(tmp)
        for model in models:
            (folder / model.name).symlink_to(model.resolve())
            for name, level in [
                ("extended", ort.GraphOptimizationLevel.ORT_ENABLE_EXTENDED),
                ("all", ort.GraphOptimizationLevel.ORT_ENABLE_ALL),
            ]:
                optimized_copy(model, level, folder / f"{model.stem}.{name}.onnx")
        subprocess.run(
            [sys.executable, source / "tools/python/create_reduced_build_config.py", folder, config.resolve()],
            check=True,
            cwd=source / "tools/python",
        )
    # The header names the temporary files; keep only the model names.
    lines = config.read_text().splitlines()
    header = ["# Operators of " + ", ".join(sorted(m.name for m in models)) + ", optimized and not."]
    config.write_text("\n".join(header + [line for line in lines if not line.startswith("#")]) + "\n")


if __name__ == "__main__":
    main()

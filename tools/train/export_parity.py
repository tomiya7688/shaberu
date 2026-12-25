#!/usr/bin/env python3
"""Writes tests/fixtures/neural_parity.json: the expected outputs of the Python feature path and the trained
network for a synthetic test signal (a formula, not recorded audio), for tests/test_neural.gd to compare with
the GDScript implementation.

The network logits are computed the way TRAINING computes its inputs: frames on the 10 ms grid of
make_dataset.py / make_sustained.py (16 kHz here, hop 160 samples, window 480), stacked by train.context_index.
The GDScript runtime sees only consecutive 30 ms frames, so the frame for runtime step t is grid row 3t. If the
runtime and training disagree on which frames form the context, tests/test_neural.gd fails.

Usage: export_parity.py <model.json> <out.json>
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import features as F  # noqa: E402
import train as T  # noqa: E402  (the training code path: context_index, HOP_PER_STEP)

GRID_HOP = 160  # 10 ms at 16 kHz
FRAME_16K = 480  # 30 ms at 16 kHz
N_RUNTIME_FRAMES = 16  # longer than the largest context lag, so every lag is exercised


def sample(i, rate):
    """The signal shared with the GDScript test (keep the two identical)."""
    t = i / rate
    x = (0.3 * math.sin(2 * math.pi * 220.0 * t)
         + 0.2 * math.sin(2 * math.pi * 1100.0 * t + 0.7)
         + 0.1 * math.sin(2 * math.pi * 2600.0 * t)
         + 0.05 * math.cos(0.001 * float(i) * float(i) + 0.3))
    return float(np.float32(x))  # the game stores samples as float32


def frames(rate, n, count, start=0, hop=None):
    hop = n if hop is None else hop
    return np.array([[sample(start + k * hop + i, rate) for i in range(n)] for k in range(count)])


def forward(model, x):
    a = x
    for li, layer in enumerate(model["layers"]):
        w = np.array(layer["w"]).reshape(layer["out"], layer["in"])
        b = np.array(layer["b"])
        a = w @ a + b
        if li < len(model["layers"]) - 1:
            a = np.maximum(a, 0.0)
    return a


def training_path_logits(model, mean, std):
    """Logits for runtime frames 0..N-1, with the context built by the training code on the 10 ms grid."""
    steps = [int(s) for s in model["context_steps"]]
    assert steps == list(F.CONTEXT), "model.json context_steps must equal features.CONTEXT (retrain or fix the file)"
    grid_n = 3 * (N_RUNTIME_FRAMES - 1) + 1
    grid = frames(16000.0, FRAME_16K, grid_n, hop=GRID_HOP)  # 10 ms grid: frame g starts at 160 g samples
    fn = (F.features_from_frames(grid) - mean) / std
    utt = np.zeros(grid_n, dtype=np.int64)
    rows = np.arange(N_RUNTIME_FRAMES) * 3  # runtime frame t starts at 480 t = grid row 3 t
    ctx = T.context_index(utt, rows)
    out = []
    for r in range(N_RUNTIME_FRAMES):
        out.append(forward(model, fn[ctx[r]].reshape(-1)).tolist())
    return out


def main():
    model = json.load(open(sys.argv[1], encoding="utf-8"))
    out_path = sys.argv[2]
    mean = np.array(model["mean"])
    std = np.array(model["std"])

    # 1) features at 48 kHz (decimated) and 44.1 kHz (fractional ratio), per 30 ms frame.
    f48 = F.features_from_rate_frames(frames(48000.0, 1440, 2), 48000.0)
    f441 = F.features_from_rate_frames(frames(44100.0, 1323, 1, start=1323 * 3), 44100.0)
    # 2) network logits, training context path (see training_path_logits).
    logits = training_path_logits(model, mean, std)
    out = {
        "features_48k": f48.tolist(),
        "features_44k1": f441.tolist(),
        "logits_train_ctx_16k": logits,
        "context_steps": [int(s) for s in model["context_steps"]],
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f)
    print("wrote", out_path, "context_steps", out["context_steps"])


if __name__ == "__main__":
    main()

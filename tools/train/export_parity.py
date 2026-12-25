#!/usr/bin/env python3
"""Writes tests/fixtures/neural_parity.json: the expected outputs of the Python feature path and the trained
network for a synthetic test signal (a formula, not recorded audio), for tests/test_neural.gd to compare with
the GDScript implementation.

Usage: export_parity.py <model.json> <out.json>
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import features as F  # noqa: E402


def sample(i, rate):
    """The signal shared with the GDScript test (keep the two identical)."""
    t = i / rate
    x = (0.3 * math.sin(2 * math.pi * 220.0 * t)
         + 0.2 * math.sin(2 * math.pi * 1100.0 * t + 0.7)
         + 0.1 * math.sin(2 * math.pi * 2600.0 * t)
         + 0.05 * math.cos(0.001 * float(i) * float(i) + 0.3))
    return float(np.float32(x))  # the game stores samples as float32


def frames(rate, n, count, start=0):
    return np.array([[sample(start + k * n + i, rate) for i in range(n)] for k in range(count)])


def forward(model, x):
    a = x
    for li, layer in enumerate(model["layers"]):
        w = np.array(layer["w"]).reshape(layer["out"], layer["in"])
        b = np.array(layer["b"])
        a = w @ a + b
        if li < len(model["layers"]) - 1:
            a = np.maximum(a, 0.0)
    return a


def main():
    model = json.load(open(sys.argv[1], encoding="utf-8"))
    out_path = sys.argv[2]
    mean = np.array(model["mean"])
    std = np.array(model["std"])

    # 1) features at 48 kHz (decimated) and 44.1 kHz (fractional ratio), per 30 ms frame.
    f48 = F.features_from_rate_frames(frames(48000.0, 1440, 2), 48000.0)
    f441 = F.features_from_rate_frames(frames(44100.0, 1323, 1, start=1323 * 3), 44100.0)
    # 2) network logits on 16 kHz frames (no decimation): 6 consecutive frames, 8 logits each.
    fr16 = frames(16000.0, 480, 6)
    feats16 = F.features_from_frames(fr16)
    fn = (feats16 - mean) / std
    logits = []
    hist = []
    for t in range(fr16.shape[0]):
        hist.insert(0, fn[t])
        hist = hist[:len(model["context_steps"])]
        while len(hist) < len(model["context_steps"]):
            hist.append(hist[-1])
        x = np.concatenate(hist)  # newest first, as in the game
        logits.append(forward(model, x).tolist())
    out = {
        "features_48k": f48.tolist(),
        "features_44k1": f441.tolist(),
        "logits_16k": logits,
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f)
    print("wrote", out_path)


if __name__ == "__main__":
    main()

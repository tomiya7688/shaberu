#!/usr/bin/env python3
"""Builds frame-level training data from Common Voice Japanese clips and their phone alignments (align_cv.py).

Every clip is decoded at 48 kHz (the game's usual capture rate) and cut into 30 ms frames on a 10 ms grid. Each
frame gets the features of features.py (exactly the per-frame path the game runs at 48 kHz) and one label:

  0 reject  (silence, pauses, consonants other than sh and n, y/w glides, leading/trailing silence)
  1 a   2 i   3 u   4 e   5 o   6 n (ん and the n consonant)   7 shi (sh and the i that follows it)
  -1 ambiguous: frame centre falls in a phone's tile but outside its CTC spike, or on a devoiced I/U (dropped)

The label comes from where the frame centre falls in the CTC spike of a phone (the part the recogniser is sure of).

Augmentation (training split only, --aug N): N extra copies of each clip with gain (-12..+6 dB), tanh drive
(shouted/clipped sound), a spectral tilt, optional low-pass (mic bandwidth), and additive noise (white, pink,
brown or babble from other training clips) at 0..25 dB SNR.

Output (not committed): <out>/<split>.npz with feats (N,25) float32, labels (N,) int8, utt (N,) int32,
speaker (N,) int32, aug (N,) int8, plus the class names.

Usage: make_dataset.py <split> <align_dir> <cv_split_dir> <out_dir> [--aug N] [--limit N]
"""
import argparse
import csv
import json
import os
import random
import subprocess
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import features as F  # noqa: E402

SR = 48000
HOP = 480  # 10 ms at 48 kHz
WIN = 1440  # 30 ms at 48 kHz
CLASS_NAMES = ["reject", "a", "i", "u", "e", "o", "n", "shi"]
PHONE_CLASS = {"a": 1, "i": 2, "u": 3, "e": 4, "o": 5, "n": 6, "N": 6, "sh": 7, "pau": 0}
DROP = {"I", "U"}  # devoiced vowels: too weak to label
SILENCE_MARGIN_S = 0.15


def decode_48k(path):
    out = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", "1", "-ar", str(SR), "-"],
        capture_output=True, check=True).stdout
    return np.frombuffer(out, dtype=np.float32).astype(np.float64)


def label_frames(phones, n_frames):
    """phones: list of [phone, t0, t1, score, s0, s1]. Returns labels (n_frames,) int8."""
    centres = (np.arange(n_frames) * HOP + WIN / 2) / SR
    labels = np.full(n_frames, -1, dtype=np.int8)
    # Inside a tile: default ambiguous. Spikes decide the label.
    for idx, (ph, t0, t1, _sc, s0, s1) in enumerate(phones):
        in_tile = (centres >= t0) & (centres < t1)
        labels[in_tile] = -1
        if ph == "pau":
            labels[in_tile] = 0
            continue
        in_spike = (centres >= s0) & (centres < s1)
        if ph in DROP:
            continue
        cls = PHONE_CLASS.get(ph, 0)
        if ph == "i" and idx > 0 and phones[idx - 1][0] == "sh":
            cls = 7
        labels[in_spike] = cls
    # Leading/trailing silence, before the first and after the last spike.
    first_s = min(p[4] for p in phones)
    last_e = max(p[5] for p in phones)
    labels[centres < first_s - SILENCE_MARGIN_S] = 0
    labels[centres > last_e + SILENCE_MARGIN_S] = 0
    # Frames inside a tile but outside every spike and not silence stay -1 (ambiguous).
    return labels


def make_noise(kind, n, rng):
    if kind == "white":
        return rng.standard_normal(n)
    spec_n = n // 2 + 1
    f = np.fft.rfftfreq(n, 1.0 / SR)
    f[0] = f[1]
    slope = {"pink": -0.5, "brown": -1.0}[kind]
    S = (f ** slope) * (rng.standard_normal(spec_n) + 1j * rng.standard_normal(spec_n))
    x = np.fft.irfft(S, n)
    return x / (np.std(x) + 1e-12)


def augment(x, rng, babble_bank):
    y = x.copy()
    y *= 10 ** (rng.uniform(-12, 6) / 20)
    if rng.random() < 0.3:
        k = rng.uniform(1.0, 4.0)
        y = np.tanh(k * y) / np.tanh(k)
    if rng.random() < 0.5:
        a = rng.uniform(-0.6, 0.6)
        y2 = y.copy()
        y2[1:] = y[1:] - a * y[:-1]
        y = y2
    if rng.random() < 0.3:
        fc = rng.uniform(3500, 8000)
        alpha = 1.0 - np.exp(-2 * np.pi * fc / SR)
        out = np.empty_like(y)
        acc = 0.0
        for i in range(len(y)):  # one-pole low-pass (only in augmented copies)
            acc += alpha * (y[i] - acc)
            out[i] = acc
        y = out
    kind = rng.choice(["white", "pink", "brown", "babble", "none"], p=[0.2, 0.2, 0.1, 0.3, 0.2])
    if kind != "none":
        if kind == "babble":
            noise = np.zeros(len(y))
            for _ in range(3):
                b = babble_bank[rng.integers(len(babble_bank))]
                if len(b) >= len(y):
                    st = rng.integers(len(b) - len(y) + 1)
                    noise += b[st:st + len(y)]
                else:
                    noise += np.resize(b, len(y))
            noise /= (np.std(noise) + 1e-12)
        else:
            noise = make_noise(kind, len(y), rng)
        snr = rng.uniform(0, 25)
        p_sig = np.mean(y ** 2) + 1e-12
        p_noise = np.mean(noise ** 2) + 1e-12
        y = y + noise * np.sqrt(p_sig / (p_noise * 10 ** (snr / 10)))
    return y


def frames_48k(x):
    n = len(x)
    if n < WIN:
        x = np.pad(x, (0, WIN - n))
        n = WIN
    k = (n - WIN) // HOP + 1
    idx = np.arange(WIN)[None, :] + HOP * np.arange(k)[:, None]
    return x[idx]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("split")
    ap.add_argument("align_dir")
    ap.add_argument("cv_dir")
    ap.add_argument("out_dir")
    ap.add_argument("--aug", type=int, default=0)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--tsv", default="")
    args = ap.parse_args()

    rng = np.random.default_rng(args.seed)
    py_rng = random.Random(args.seed)
    align_path = os.path.join(args.align_dir, args.split + ".jsonl")
    recs = [json.loads(line) for line in open(align_path, encoding="utf-8")]
    if args.limit:
        recs = recs[: args.limit]
    speakers = {}
    spk_of = {}
    if args.tsv:
        for r in csv.DictReader(open(args.tsv, encoding="utf-8"), delimiter="\t", quoting=csv.QUOTE_NONE):
            spk_of[r["path"]] = speakers.setdefault(r["client_id"], len(speakers))

    babble_bank = []
    if args.aug > 0:
        # Babble comes from other training clips (never from the evaluation splits).
        bank_src = [r for r in recs]
        for r in py_rng.sample(bank_src, min(60, len(bank_src))):
            babble_bank.append(decode_48k(os.path.join(args.cv_dir, r["clip"])))

    feats, labels, utt, spk, aug_flag = [], [], [], [], []
    n_total = 0
    for u, r in enumerate(recs):
        x = decode_48k(os.path.join(args.cv_dir, r["clip"]))
        versions = [(x, 0)]
        for _ in range(args.aug):
            versions.append((augment(x, rng, babble_bank), 1))
        for sig, flag in versions:
            fr = frames_48k(sig)
            f = F.features_from_rate_frames(fr, SR)
            lab = label_frames(r["phones"], len(fr))
            feats.append(f.astype(np.float32))
            labels.append(lab)
            utt.append(np.full(len(fr), n_total, dtype=np.int32))
            spk.append(np.full(len(fr), spk_of.get(r["clip"], -1), dtype=np.int32))
            aug_flag.append(np.full(len(fr), flag, dtype=np.int8))
            n_total += 1
        if u % 500 == 0:
            print(f"{args.split}: {u}/{len(recs)}", flush=True)

    feats = np.concatenate(feats)
    labels = np.concatenate(labels)
    utt = np.concatenate(utt)
    spk = np.concatenate(spk)
    aug_flag = np.concatenate(aug_flag)
    os.makedirs(args.out_dir, exist_ok=True)
    out = os.path.join(args.out_dir, args.split + ".npz")
    np.savez(out, feats=feats, labels=labels, utt=utt, speaker=spk, aug=aug_flag,
             class_names=np.array(CLASS_NAMES))
    counts = np.bincount(labels[labels >= 0], minlength=len(CLASS_NAMES))
    print("wrote", out, "frames", len(labels), "labelled per class", dict(zip(CLASS_NAMES, counts.tolist())))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Augmented copies of the VocalSet training tones (vocal-tract / pitch perturbation by resampling).

Resampling a tone by factor r (play it back at rate SR*r and read it at SR) scales pitch and formants together,
which is a crude vocal-tract-length change. Copies are made only for singers NOT in --holdout. Each copy gets a
random gain and a small amount of noise. Labels and frame grid are those of make_sustained.py (same features).

Usage: make_sustained_aug.py <vocalset_long_dir> <out.npz> --holdout=f3,f7,m2,m9 --factors=0.88,0.94,1.06,1.12
"""
import argparse
import os
import sys
from multiprocessing import Pool

import numpy as np
from scipy.signal import resample_poly

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import features as F  # noqa: E402
import make_sustained as S  # noqa: E402

_ARGS = {}


def perturb(x, factor, rng):
    # factor > 1: higher pitch/formants (shorter tone); implemented as a rate change then back to SR
    up = int(round(factor * 1000))
    y = resample_poly(x, 1000, up)  # play x faster/slower by factor
    y = y * (10 ** (rng.uniform(-4, 4) / 20.0))
    y = y + rng.normal(0.0, 10 ** (rng.uniform(-60, -40) / 20.0), size=len(y))
    return y


def one(job):
    path, vowel, singer, factor, seed = job
    rng = np.random.default_rng(seed)
    x = S.load_48k(path)
    a, b = S.steady_bounds(x)
    x = perturb(x, factor, rng)
    a, b = int(a / factor), int(b / factor)
    HOP, WIN = S.HOP, S.WIN
    if len(x) < WIN:
        return None
    fr = np.stack([x[k * HOP:k * HOP + WIN] for k in range((len(x) - WIN) // HOP + 1)])
    f = F.features_from_rate_frames(fr, S.SR)
    centres = np.arange(len(fr)) * HOP + WIN / 2
    lab = np.full(len(fr), -1, dtype=np.int8)
    rms = np.sqrt(np.mean(fr ** 2, axis=1))
    steady = (centres >= a) & (centres < b) & (rms > 0.01)
    lab[steady] = S.VOWEL_CLASS[vowel]
    return f.astype(np.float32), lab, singer


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("root")
    ap.add_argument("out")
    ap.add_argument("--holdout", default="")
    ap.add_argument("--factors", default="0.88,0.94,1.06,1.12")
    ap.add_argument("--workers", type=int, default=4)
    args = ap.parse_args()
    holdout = set(s for s in args.holdout.split(",") if s)
    factors = [float(v) for v in args.factors.split(",") if v]
    rows = [r for r in S.tones(args.root) if r["singer"] not in holdout]
    jobs = []
    for fi, fac in enumerate(factors):
        for ri, r in enumerate(rows):
            jobs.append((r["path"], r["vowel"], r["singer"], fac, 1000 * fi + ri))
    print("tones", len(rows), "factors", factors, "jobs", len(jobs), flush=True)
    feats, labels, utt, spk = [], [], [], []
    spk_ids = {s: i for i, s in enumerate(sorted({r["singer"] for r in rows}))}
    with Pool(args.workers) as pool:
        for ui, res in enumerate(pool.imap(one, jobs, chunksize=8)):
            if res is None:
                continue
            f, lab, singer = res
            feats.append(f)
            labels.append(lab)
            utt.append(np.full(len(lab), ui, dtype=np.int32))
            spk.append(np.full(len(lab), spk_ids[singer], dtype=np.int16))
    feats = np.concatenate(feats)
    labels = np.concatenate(labels)
    np.savez(args.out, feats=feats, labels=labels, utt=np.concatenate(utt), speaker=np.concatenate(spk),
             aug=np.ones(len(labels), dtype=np.int8), class_names=np.array(S.CLASS_NAMES))
    counts = {c: int((labels == i).sum()) for i, c in enumerate(S.CLASS_NAMES)}
    print("wrote", args.out, "frames", len(labels), "labelled", counts, flush=True)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Frame dataset for the speaker-independent recogniser, built from the open data (open/manifest.csv) and the
synthetic corpus (synth/manifest.csv). Replaces the aligned Common Voice dataset of make_dataset.py for v5.

Frames: 30 ms windows on a 10 ms grid at 16 kHz (480 samples, hop 160), each with the features of features.py.
This is the same frame the game cuts at 16 kHz after its decimation, and the context lags of train.py
(--context 0,1,2,3,4, i.e. 30 ms steps) are the runtime history: frames 0..120 ms back. Training windows lie
inside the clip, and the first frame is repeated at the clip start, as at runtime after reset_history().

Labels (6 classes, see CLASS_NAMES; the game uses a, i (only inside ya), e, o, n and reject):
  CV segments: frame centre inside the core grown by --pad (default -15 ms: shrunk) -> that vowel. Frame centre at
    least --guard (default 45 ms) outside the core, and not within --guard of any other annotated core of the same
    source clip -> reject (ordinary speech and silence around the vowel). Everything else -> -1 (dropped).
  VocalSet (sustained tones, no core times): the clip minus 30 ms at each edge -> its vowel. No reject frames.
  Synthetic: clip minus 30 ms at each edge, loud frames (RMS >= 0.01, the game's MIN_RMS) -> vowel; quiet -> reject.
  Noise clips (train only): white, pink, brown and hum noise at -50..-16 dBFS RMS -> all reject.
Licences: synthetic rows whose licence_source contains MBROLA or CAPTAIN (CC-BY-NC-SA) are excluded, as are all
test rows. Nothing from a test speaker or test voice is read by this script when --splits excludes test.

Isolated-sound copies (train only, --cut-prob): the clip is cut to the core +-40 ms and the rest is zeros or a quiet
floor, as in the game's eval cuts (make_eval_clips.py). Without these the model only saw vowels inside 0.15 s of speech.

Augmentation (train only, --aug-prob): one copy per clip with probability p: gain -8..+6 dB, tanh drive,
white/pink noise at 8..25 dB SNR. Labels of the copy follow the original clip's times.

Usage: build_open_dataset.py <out_dir> [--splits train,dev] [--aug-prob 0.5] [--cut-prob 0.0] [--pad -0.015]
                 [--guard 0.045] [--noise-clips 4000] [--workers 4]
(The v5e candidate: --pad 0.03 --guard 0.06 --cut-prob 0.5.)
Writes <out_dir>/<split>.npz with feats (N,25) float32, labels (N,) int8, utt (N,) int32, speaker (N,) int32,
source (N,) int8 (0 cv, 1 vocalset, 2 synth, 3 noise), aug (N,) int8, class_names.
"""
import argparse
import csv
import math
import os
import random
import sys
import wave
from collections import defaultdict
from multiprocessing import Pool

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import features as F  # noqa: E402

OPEN = "/home/user/voice-data/open"
SYNTH = "/home/user/voice-data/synth"
CLASS_NAMES = ["reject", "a", "i", "e", "o", "n"]
CLS = {n: i for i, n in enumerate(CLASS_NAMES)}
SR = 16000
WIN = 480
HOP = 160
PAD = -0.015  # vowel frames: centre within the core shrunk by this (negative) or grown by this (positive) margin
GUARD = 0.045  # reject frames must be this far from the core (and from other cores of the clip)
MIN_RMS = 0.01
CUT_MARGIN = 0.04  # the isolated-sound view keeps the core +-40 ms (make_eval_clips.py)
SOURCE_CODE = {"cv": 0, "vocalset": 1, "synth": 2, "noise": 3}


def read_wav(path):
    with wave.open(path, "rb") as w:
        assert w.getframerate() == SR and w.getsampwidth() == 2 and w.getnchannels() == 1, path
        raw = w.readframes(w.getnframes())
    return np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0


def frame_matrix(x):
    n = (len(x) - WIN) // HOP + 1
    if n <= 0:
        return np.zeros((0, WIN))
    idx = np.arange(WIN)[None, :] + HOP * np.arange(n)[:, None]
    return x[idx]


def frame_rms(frames):
    return np.sqrt(np.mean(frames * frames, axis=1)) if len(frames) else np.zeros(0)


def centres(n):
    return (HOP * np.arange(n) + WIN / 2) / SR


def cv_labels(c, cs, ce, guards, cls, pad, guard):
    y = np.full(len(c), -1, dtype=np.int8)
    inside = (c >= cs - pad) & (c <= ce + pad)
    y[inside] = cls
    outside = (c < cs - guard) | (c > ce + guard)
    for gs, ge in guards:
        outside &= ~((c >= gs - guard) & (c <= ge + guard))
    y[outside & ~inside] = CLS["reject"]
    return y


def make_noise(rng, n_samples):
    kind = rng.choice(["white", "pink", "brown", "hum"])
    w = rng.standard_normal(n_samples)
    if kind == "white":
        s = w
    elif kind == "pink":
        s = np.fft.irfft(np.fft.rfft(w) / np.sqrt(np.maximum(np.arange(n_samples // 2 + 1), 1.0)), n_samples)
    elif kind == "brown":
        s = np.cumsum(w)
        s = s - s.mean()
    else:
        t = np.arange(n_samples) / SR
        f0 = rng.uniform(40, 120)
        s = np.sin(2 * math.pi * f0 * t) + 0.5 * np.sin(2 * math.pi * 2 * f0 * t) + 0.05 * w
    s = s / (np.sqrt(np.mean(s * s)) + 1e-12)
    rms = 10 ** (rng.uniform(-50, -16) / 20)
    return s * rms


def augment(x, rng):
    y = x * 10 ** (rng.uniform(-8, 6) / 20)
    if rng.random() < 0.3:
        k = rng.uniform(1.0, 4.0)
        y = np.tanh(k * y) / math.tanh(k)
    if rng.random() < 0.6:
        n = rng.standard_normal(len(y))
        if rng.random() < 0.5:
            n = np.cumsum(n)
            n = n - n.mean()
        n = n / (np.sqrt(np.mean(n * n)) + 1e-12)
        snr = rng.uniform(8, 25)
        p = np.sqrt(np.mean(y * y)) + 1e-9
        y = y + n * p / (10 ** (snr / 20))
    return np.clip(y, -1.0, 1.0)


def process(job):
    """job: dict with path, kind ('cv'|'vocalset'|'synth'|'noise'), label, cs, ce, guards, aug, seed."""
    rng = np.random.default_rng(job["seed"])
    if job["kind"] == "noise":
        x = make_noise(rng, SR * 1)  # 1 s
        if job["aug"]:
            x = augment(x, rng)
        fr = frame_matrix(x)
        y = np.full(len(fr), CLS["reject"], dtype=np.int8)
        return features_of(fr), y
    x = read_wav(job["path"])
    if job.get("cut"):
        # Isolated-sound view (as the game sees a sound after silence, and as make_eval_clips.py cuts it): only the
        # core +-40 ms is kept, the rest is digital silence or a quiet noise floor.
        t = np.arange(len(x)) / SR
        keep = (t >= job["cs"] - CUT_MARGIN) & (t <= job["ce"] + CUT_MARGIN)
        floor = 0.0 if rng.random() < 0.5 else 10 ** (rng.uniform(-70, -50) / 20) * rng.standard_normal(len(x))
        x = np.where(keep, x, floor)
    if job["aug"]:
        x = augment(x, rng)
    fr = frame_matrix(x)
    c = centres(len(fr))
    if job["kind"] == "cv":
        y = cv_labels(c, job["cs"], job["ce"], job["guards"], CLS[job["label"]], job["pad"], job["guard"])
    else:
        dur = len(x) / SR
        ok = (c >= 0.03) & (c <= dur - 0.03)
        y = np.full(len(fr), -1, dtype=np.int8)
        if job["kind"] == "vocalset":
            y[ok] = CLS[job["label"]]
        else:  # synth: loud frames are the vowel, quiet ones reject
            rms = frame_rms(fr)
            y[ok & (rms >= MIN_RMS)] = CLS[job["label"]]
            y[ok & (rms < MIN_RMS)] = CLS["reject"]
    return features_of(fr), y


def features_of(fr):
    if len(fr) == 0:
        return np.zeros((0, F.FEAT_DIM), dtype=np.float32)
    return F.features_from_frames(fr).astype(np.float32)


def load_rows(splits):
    rows = []
    for r in csv.DictReader(open(os.path.join(OPEN, "manifest.csv"), encoding="utf-8")):
        if r["split"] not in splits or r["eval_only"] == "True":
            continue
        rows.append({"kind": "vocalset" if r["source"].startswith("VocalSet") else "cv",
                     "path": os.path.join(OPEN, r["path"]), "label": r["label"], "speaker": r["speaker"],
                     "split": r["split"], "clip": r["source_clip"], "cs": r["core_start_s"],
                     "ce": r["core_end_s"], "source": r["source"]})
    # Cores of every annotated segment, per source clip, from the whole manifest (guards must see all of them).
    cores = defaultdict(list)
    for r in csv.DictReader(open(os.path.join(OPEN, "manifest.csv"), encoding="utf-8")):
        if r["core_start_s"] != "":
            cores[r["source_clip"]].append((float(r["core_start_s"]), float(r["core_end_s"]), r["path"]))
    for r in rows:
        if r["kind"] == "cv":
            r["cs"], r["ce"] = float(r["cs"]), float(r["ce"])
            r["guards"] = [(s, e) for s, e, p in cores[r["clip"]] if p != os.path.relpath(r["path"], OPEN)]
        else:
            r["cs"] = r["ce"] = 0.0
            r["guards"] = []
    return rows


def load_synth(splits):
    rows = []
    for r in csv.DictReader(open(os.path.join(SYNTH, "manifest.csv"), encoding="utf-8")):
        lic = r["licence_source"]
        if r["split"] not in splits:
            continue  # test voices are never read for training
        if "MBROLA" in lic or "CAPTAIN" in lic or "NC" in lic.split("-"):
            continue  # non-commercial voices: excluded
        if r["label"] not in CLS:
            continue
        rows.append({"kind": "synth", "path": os.path.join(SYNTH, r["path"]), "label": r["label"],
                     "speaker": r["voice_id"], "split": r["split"], "licence": lic})
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out_dir")
    ap.add_argument("--splits", default="train,dev")
    ap.add_argument("--aug-prob", type=float, default=0.5)
    ap.add_argument("--noise-clips", type=int, default=4000)
    ap.add_argument("--cut-prob", type=float, default=0.0, help="train: copy of a CV clip cut to core +-40 ms")
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--pad", type=float, default=PAD, help="vowel band around the core, seconds (negative shrinks)")
    ap.add_argument("--guard", type=float, default=GUARD, help="reject band starts this far outside the core")
    args = ap.parse_args()
    splits = args.splits.split(",")
    assert "test" not in splits, "the test split is for final evaluation only"
    os.makedirs(args.out_dir, exist_ok=True)
    rng = random.Random(args.seed)
    rows = load_rows(splits) + load_synth(splits)
    if args.limit:
        rows = rows[:args.limit]
    for split in splits:
        jobs = []
        srows = [r for r in rows if r["split"] == split]
        for i, r in enumerate(srows):
            base = {"kind": r["kind"], "path": r["path"], "label": r["label"], "cs": r.get("cs", 0.0),
                    "pad": args.pad, "guard": args.guard,
                    "ce": r.get("ce", 0.0), "guards": r.get("guards", []), "seed": args.seed * 1000003 + i,
                    "speaker": r["speaker"]}
            jobs.append(dict(base, aug=False))
            if split == "train" and rng.random() < args.aug_prob:
                jobs.append(dict(base, aug=True, seed=base["seed"] + 7))
            if split == "train" and r["kind"] == "cv" and rng.random() < args.cut_prob:
                jobs.append(dict(base, aug=False, cut=True, seed=base["seed"] + 13))
        if split == "train":
            for k in range(args.noise_clips):
                jobs.append({"kind": "noise", "path": None, "label": "reject", "cs": 0, "ce": 0, "guards": [],
                             "pad": 0, "guard": 0,
                             "aug": rng.random() < 0.5, "seed": args.seed * 999 + k,
                             "speaker": "noise-%d" % k})
        with Pool(args.workers) as pool:
            results = pool.map(process, jobs, chunksize=64)
        feats, labels, utt, spk, src, aug = [], [], [], [], [], []
        speaker_ids = {}
        for uid, (j, (f, y)) in enumerate(zip(jobs, results)):
            # All frames of a clip are kept, -1 included, so that the context of each frame is contiguous in time.
            if len(y) == 0:
                continue
            n = len(y)
            who = j["speaker"]
            code = SOURCE_CODE["noise"] if j["kind"] == "noise" else SOURCE_CODE[j["kind"]]
            if who not in speaker_ids:
                speaker_ids[who] = len(speaker_ids)
            feats.append(f)
            labels.append(y)
            utt.append(np.full(n, uid, dtype=np.int32))
            spk.append(np.full(n, speaker_ids[who], dtype=np.int32))
            src.append(np.full(n, code, dtype=np.int8))
            aug.append(np.full(n, 1 if j["aug"] else 0, dtype=np.int8))
        if not feats:
            print(split, "no rows", flush=True)
            continue
        out = os.path.join(args.out_dir, split + ".npz")
        np.savez(out, feats=np.concatenate(feats), labels=np.concatenate(labels),
                 utt=np.concatenate(utt), speaker=np.concatenate(spk), source=np.concatenate(src),
                 aug=np.concatenate(aug), class_names=np.array(CLASS_NAMES))
        ls = np.concatenate(labels)
        print(split, "clips", len(jobs), "frames", len(ls), "per class",
              {CLASS_NAMES[c]: int((ls == c).sum()) for c in range(len(CLASS_NAMES))}, "dropped", int((ls < 0).sum()),
              "speakers", len(speaker_ids), flush=True)


if __name__ == "__main__":
    main()

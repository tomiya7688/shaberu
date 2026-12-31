#!/usr/bin/env python3
"""Cache per-frame 16 kHz power spectra (257 bins) so feature variants can be tested without re-decoding audio.

Frames follow the game path: 30 ms at 48 kHz on a 10 ms grid, per-frame decimation to 16 kHz (features.resample_matrix),
pre-emphasis, Hamming, 512-point FFT. Labels for training clips come from make_dataset.label_frames (clean only).

Usage: pspec.py train|dev  -> /home/user/voice-data/exp/<split>_P.npz
       pspec.py eval       -> /home/user/voice-data/exp/eval_P.npz   (eval/test, eval/m_final, eval/m_testspeech wavs)
"""
import csv
import json
import os
import subprocess
import sys
from multiprocessing import Pool

import numpy as np
import scipy.io.wavfile as wavfile

TRAIN_DIR = "/home/user/voice-game/.worktrees/model/tools/train"
sys.path.insert(0, TRAIN_DIR)
import features as F  # noqa: E402
import make_dataset as M  # noqa: E402

OUT = "/home/user/voice-data/exp"
DATA = "/home/user/voice-data"
RS = F.resample_matrix(M.WIN, M.SR)  # (480, 1440)
WIN16 = F.window()


def power16(x16):
    """x16: (N, 480) frames at 16 kHz -> (N, 257) |FFT|^2 after pre-emphasis and Hamming (game order)."""
    x = np.asarray(x16, dtype=np.float64)[:, :F.FRAME]
    prev = np.concatenate([np.zeros((x.shape[0], 1)), x[:, :-1]], axis=1)
    e = (x - F.PREEMPH * prev) * WIN16
    buf = np.zeros((x.shape[0], F.NFFT))
    buf[:, :F.FRAME] = e
    spec = np.fft.rfft(buf, axis=1)
    return (spec.real ** 2 + spec.imag ** 2).astype(np.float32)


def power48(x48):
    fr = M.frames_48k(x48)
    return power16(fr @ RS.T)


def decode_mp3(path):
    out = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", "1", "-ar", str(M.SR), "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(out, dtype=np.float32).astype(np.float64)


def _train_job(rec):
    clip, phones, cv_dir = rec
    x = decode_mp3(os.path.join(cv_dir, clip))
    fr = M.frames_48k(x)
    P = power16(fr @ RS.T)
    lab = M.label_frames(phones, len(fr))
    return P, lab


def build_split(split, cv_dir):
    recs = [json.loads(line) for line in open(os.path.join(DATA, "align", split + ".jsonl"), encoding="utf-8")]
    jobs = [(r["clip"], r["phones"], cv_dir) for r in recs]
    Ps, labs, utts = [], [], []
    with Pool(4) as pool:
        for u, (P, lab) in enumerate(pool.imap(_train_job, jobs, chunksize=8)):
            Ps.append(P)
            labs.append(lab)
            utts.append(np.full(len(lab), u, dtype=np.int32))
            if u % 500 == 0:
                print(split, u, len(jobs), flush=True)
    os.makedirs(OUT, exist_ok=True)
    np.savez(os.path.join(OUT, split + "_P.npz"), P=np.concatenate(Ps), labels=np.concatenate(labs),
             utt=np.concatenate(utts))
    print("saved", split, flush=True)


def _eval_job(args):
    path, kind = args
    _, x = wavfile.read(path)
    x = x.astype(np.float64) / 32768.0
    return power48(x)


def build_eval():
    sets = {
        "test": os.path.join(DATA, "eval", "test"),
        "m_final": os.path.join(DATA, "eval", "m_final"),
        "m_testspeech": os.path.join(DATA, "eval", "m_testspeech"),
    }
    arrays, names, sets_of = {}, [], {}
    for tag, d in sets.items():
        man = list(csv.DictReader(open(os.path.join(d, "manifest.tsv"), encoding="utf-8"), delimiter="\t"))
        paths = [os.path.join(d, r["file"]) for r in man]
        with Pool(4) as pool:
            Ps = pool.map(_eval_job, [(p, tag) for p in paths])
        for r, P in zip(man, Ps):
            key = tag + "/" + r["file"]
            arrays[key] = P
        names.append(tag)
        print("eval", tag, len(paths), flush=True)
    os.makedirs(OUT, exist_ok=True)
    np.savez(os.path.join(OUT, "eval_P.npz"), **{k.replace("/", "__"): v for k, v in arrays.items()})
    print("saved eval", flush=True)


if __name__ == "__main__":
    what = sys.argv[1]
    if what == "train":
        build_split("train", os.path.join(DATA, "cv", "train", "ja_train_0"))
    elif what == "dev":
        build_split("dev", os.path.join(DATA, "cv", "dev", "ja_dev_0"))
    elif what == "eval":
        build_eval()

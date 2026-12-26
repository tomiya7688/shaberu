#!/usr/bin/env python3
"""Second evaluation manifest: lengthened ("held") sounds with room noise, from speakers never trained on.

PROCESSED / SYNTHETIC. Nothing here is a recording of a held sound. Each clip is built from a real Common Voice
Japanese segment (CC0-1.0, the same source as the existing eval sets) as follows:
  1. the steady middle of the segment's forced-alignment core (labels from the aligner, see docs/voice-model-data.md)
     is looped with short random-offset cross-fades to a target length of 0.2 to 0.5 s (overlap-add, not time-stretch);
  2. the held sound is convolved with a synthetic room impulse response (exponentially decaying noise, RT60 0.15 to
     0.45 s, direct path kept);
  3. a continuous room-noise floor (pink noise, 20 to 30 dB below the held sound) fills the whole 4.2 s slot, so there
     is no digital silence around the sound. Onset is 0.4 s, as in the existing eval manifests.
Gains are random (-6 to +3 dB). Output: 16-bit mono 48 kHz WAVs and a manifest in the mic_harness format.

Speakers: `dev` split speakers (selection only) or `test` split speakers (held-out report). Neither is in the training
data (`tools/train/build_open_dataset.py` refuses the test split, and dev is used for selection only). VocalSet is not
used here. Sounds: a, i, e, o, n. The sounds u, shi and the ya composite are not in the open data, so they are not in
this manifest.

Usage: make_realistic_held.py <split: dev|test> <out_dir> [--per-sound 60] [--seed 1]
"""
import argparse
import csv
import os
import random
import sys

import numpy as np
import soundfile as sf
from scipy.signal import fftconvolve, resample_poly

OPEN = "/home/user/voice-data/open"
SR_IN = 16000
SR_OUT = 48000
SLOT_S = 4.2
LEAD_S = 0.4
SOUNDS = ["a", "i", "e", "o", "n"]
# Expected commands, as in the existing test manifest (eval/test/manifest.tsv).
COMMANDS = {"a": "jump", "e": "stop:held", "i": "", "o": "crouch:held", "n": "big_jump"}


def pink(n, rng):
    w = rng.standard_normal(n)
    f = np.fft.rfft(w)
    k = np.arange(len(f), dtype=np.float64)
    k[0] = 1.0
    f = f / np.sqrt(k)
    x = np.fft.irfft(f, n)
    return x / (np.std(x) + 1e-12)


def room_ir(rng, sr):
    rt60 = rng.uniform(0.15, 0.45)
    n = int(0.45 * sr)
    t = np.arange(n) / sr
    tail = rng.standard_normal(n) * np.exp(-6.9 * t / rt60)
    tail[0] = 0.0
    ir = np.zeros(n)
    ir[0] = 1.0
    ir += 0.6 * tail / (np.std(tail) + 1e-12) * 0.2
    return ir / np.sqrt(np.sum(ir ** 2))


def hold(core, target_n, rng):
    """Loop the steady middle of `core` with random-offset cross-fades to target_n samples."""
    m = len(core)
    a, b = int(0.25 * m), int(0.75 * m)
    steady = core[a:b] if b - a > int(0.03 * SR_IN) else core
    L = len(steady)
    xf = max(1, int(0.015 * SR_IN))
    seg = max(int(0.05 * SR_IN), min(L, int(0.06 * SR_IN)))
    out = np.zeros(target_n)
    pos = 0
    while pos < target_n:
        s0 = rng.integers(0, max(1, L - seg))
        chunk = steady[s0:s0 + seg]
        if len(chunk) < seg:
            chunk = np.pad(chunk, (0, seg - len(chunk)))
        w = np.ones(seg)
        w[:xf] = np.linspace(0, 1, xf)
        w[-xf:] = np.linspace(1, 0, xf)
        end = min(target_n, pos + seg)
        out[pos:end] += (chunk * w)[: end - pos]
        pos += seg - xf
    fade_in = int(0.02 * SR_IN)
    fade_out = int(0.04 * SR_IN)
    env = np.ones(target_n)
    env[:fade_in] = np.linspace(0, 1, fade_in)
    env[-fade_out:] = np.linspace(1, 0, fade_out)
    return out * env


def load_core(row, root):
    x, sr = sf.read(os.path.join(root, row["path"]), dtype="float64")
    if x.ndim > 1:
        x = x.mean(1)
    assert sr == SR_IN, (row["path"], sr)
    cs, ce = float(row["core_start_s"]), float(row["core_end_s"])
    return x[int(cs * sr):int(ce * sr)]


def build_clip(core, rng):
    dur = round(rng.uniform(0.2, 0.5), 2)
    n_held = int(round(dur * SR_IN))
    held = hold(core, n_held, rng)
    ir = room_ir(rng, SR_IN)
    held = fftconvolve(held, ir)[:n_held]
    rms = np.sqrt(np.mean(held ** 2)) + 1e-9
    snr_db = rng.uniform(20, 30)
    total = int(round(SLOT_S * SR_IN))
    noise = pink(total, rng)
    noise *= (rms / 10 ** (snr_db / 20)) / (np.std(noise) + 1e-12)
    clip = noise.copy()
    onset = int(round(LEAD_S * SR_IN))
    clip[onset:onset + len(held)] += held
    gain = 10 ** (rng.uniform(-6, 3) / 20)
    clip *= gain
    peak = np.max(np.abs(clip))
    if peak > 0.95:
        clip *= 0.95 / peak
    clip48 = resample_poly(clip, SR_OUT, SR_IN)
    return clip48, dur, snr_db


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("split", choices=["dev", "test"])
    ap.add_argument("out_dir")
    ap.add_argument("--per-sound", type=int, default=60)
    ap.add_argument("--seed", type=int, default=1)
    args = ap.parse_args()
    rng = np.random.default_rng(args.seed)
    prng = random.Random(args.seed)
    with open(os.path.join(OPEN, "manifest.csv"), newline="", encoding="utf-8") as f:
        rows = [r for r in csv.DictReader(f) if r["split"] == args.split and r["label"] in SOUNDS
                and r["source"].startswith("Common Voice")]
    os.makedirs(args.out_dir, exist_ok=True)
    header = ["file", "voice", "kana", "expected_sound", "expected_commands", "level", "noise", "held", "dur",
              "onset_s", "duration_s"]
    out_rows = []
    for snd in SOUNDS:
        cand = [r for r in rows if r["label"] == snd and 0.03 <= float(r["core_end_s"]) - float(r["core_start_s"]) <= 0.4]
        by_spk = {}
        for r in cand:
            by_spk.setdefault(r["speaker"], []).append(r)
        spks = sorted(by_spk)
        prng.shuffle(spks)
        chosen = []
        k = 0
        while len(chosen) < args.per_sound and any(by_spk.values()):
            s = spks[k % len(spks)]
            if by_spk[s]:
                chosen.append(by_spk[s].pop(prng.randrange(len(by_spk[s]))))
            k += 1
            if k > 10 * len(spks) * args.per_sound:
                break
        for i, r in enumerate(chosen):
            core = load_core(r, OPEN)
            clip, dur, snr = build_clip(core, rng)
            name = "%s__held__%s__%04d.wav" % (snd, r["speaker"].replace("cvja-", "")[:8], i)
            sf.write(os.path.join(args.out_dir, name), clip.astype(np.float32), SR_OUT, subtype="PCM_16")
            out_rows.append({"file": name, "voice": r["speaker"][-8:], "kana": snd, "expected_sound": snd,
                             "expected_commands": COMMANDS[snd], "level": "normal", "noise": "room-pink",
                             "held": "1", "dur": "held-%.2fs" % dur, "onset_s": "%.3f" % LEAD_S,
                             "duration_s": "%.3f" % SLOT_S})
        print(snd, "clips", len(chosen), "speakers", len({r["speaker"] for r in chosen}), file=sys.stderr)
    with open(os.path.join(args.out_dir, "manifest.tsv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=header, delimiter="\t")
        w.writeheader()
        w.writerows(out_rows)
    print("wrote", len(out_rows), "clips to", args.out_dir, file=sys.stderr)


if __name__ == "__main__":
    main()

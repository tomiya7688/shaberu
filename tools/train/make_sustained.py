#!/usr/bin/env python3
"""Sustained-vowel data from VocalSet (CC BY 4.0, Wilkins et al., ISMIR 2018), for the game's held sounds.

Two modes:
  dataset  <vocalset_long_dir> <out.npz> --holdout=s1,s2,...
           Frame features (48 kHz, 30 ms frames on a 10 ms grid, same features as make_dataset.py) of the steady
           middle of each long tone. Labels: a=1 i=2 u=3 e=4 o=5; the first and last 0.3 s are ignored (-1).
           Singers in --holdout are NOT written (they are the evaluation speakers).
  clips    <vocalset_long_dir> <out_dir> --holdout=... [--per-vowel N] [--seed S]
           Game-format evaluation clips from the held-out singers only: a/i/u/e/o cut to 0.2, 0.3 and 0.5 s
           (steady middle of a tone, 0.4 s lead, 4.2 s slot), plus ya = i cut + 20 ms + a cut from another tone of
           the same singer. Writes 16-bit mono 48 kHz WAVs and manifest.tsv (mic_harness format).

Singers are named like f1, m10 in the file names. VocalSet has 20 singers. Audio is never committed.
"""
import argparse
import csv
import glob
import os
import random
import re
import sys
import wave

import numpy as np
from scipy.signal import resample_poly

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import features as F  # noqa: E402

SR = 48000
HOP = 480
WIN = 1440
VOWEL_CLASS = {"a": 1, "i": 2, "u": 3, "e": 4, "o": 5}
CLASS_NAMES = ["reject", "a", "i", "u", "e", "o", "n", "shi"]
EDGE_S = 0.3
KEEP = ("straight", "forte", "pp", "messa")  # steady tones; trill and inhaled are excluded
LEAD_S = 0.4
SLOT_S = 4.2


def tones(root):
    out = []
    for p in sorted(glob.glob(os.path.join(root, "FULL", "*", "long_tones", "*", "*.wav"))):
        name = os.path.basename(p)
        m = re.match(r"([fm]\d+)_long_(\w+)_([aeiou])\.wav$", name)
        if not m or m.group(2) not in KEEP:
            continue
        out.append({"path": p, "singer": m.group(1), "vowel": m.group(3), "tech": m.group(2)})
    return out


def load_48k(path):
    import soundfile as sf
    x, sr = sf.read(path, dtype="float64")
    if x.ndim > 1:
        x = x.mean(1)
    if sr != SR:
        x = resample_poly(x, SR, sr)
    return x


def steady_bounds(x):
    n = len(x)
    return int(EDGE_S * SR), n - int(EDGE_S * SR)


def dataset(root, out, holdout):
    rows = tones(root)
    singers = sorted({r["singer"] for r in rows})
    keep = [r for r in rows if r["singer"] not in holdout]
    print("singers", len(singers), "train singers", len(singers) - len(set(holdout) & set(singers)),
          "tones kept", len(keep), "held-out tones", len(rows) - len(keep))
    feats, labels, utt, spk = [], [], [], []
    spk_ids = {s: i for i, s in enumerate(sorted({r["singer"] for r in keep}))}
    for ui, r in enumerate(keep):
        x = load_48k(r["path"])
        a, b = steady_bounds(x)
        fr = np.stack([x[k * HOP:k * HOP + WIN] for k in range((len(x) - WIN) // HOP + 1)])
        f = F.features_from_rate_frames(fr, SR)
        centres = (np.arange(len(fr)) * HOP + WIN / 2)
        lab = np.full(len(fr), -1, dtype=np.int8)
        rms = np.sqrt(np.mean(fr ** 2, axis=1))
        steady = (centres >= a) & (centres < b) & (rms > 0.01)
        lab[steady] = VOWEL_CLASS[r["vowel"]]
        feats.append(f.astype(np.float32))
        labels.append(lab)
        utt.append(np.full(len(fr), ui, dtype=np.int32))
        spk.append(np.full(len(fr), spk_ids[r["singer"]], dtype=np.int16))
    feats = np.concatenate(feats)
    labels = np.concatenate(labels)
    np.savez(out, feats=feats, labels=labels, utt=np.concatenate(utt), speaker=np.concatenate(spk),
             aug=np.zeros(len(labels), dtype=np.int8), class_names=np.array(CLASS_NAMES))
    counts = {c: int((labels == i).sum()) for i, c in enumerate(CLASS_NAMES)}
    print("wrote", out, "frames", len(labels), "labelled", counts)


def write_wav(path, x):
    y = np.clip(x, -1, 1)
    pcm = (y * 32767).astype("<i2").tobytes()
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm)


def clips(root, out_dir, holdout, per_vowel, seed):
    rng = random.Random(seed)
    rows = [r for r in tones(root) if r["singer"] in holdout]
    os.makedirs(out_dir, exist_ok=True)
    manifest = []
    idx = 0
    by_singer_vowel = {}
    for r in rows:
        by_singer_vowel.setdefault((r["singer"], r["vowel"]), []).append(r)
    for dur in (0.2, 0.3, 0.5):
        for singer in sorted(holdout):
            for vowel in ["a", "i", "u", "e", "o"]:
                cands = by_singer_vowel.get((singer, vowel), [])
                for k in range(min(per_vowel, len(cands))):
                    r = cands[k % len(cands)]
                    x = load_48k(r["path"])
                    a, b = steady_bounds(x)
                    start = rng.randint(a, max(a, b - int(dur * SR)))
                    seg = x[start:start + int(dur * SR)]
                    slot = np.zeros(int(SLOT_S * SR))
                    lead = int(LEAD_S * SR)
                    slot[lead:lead + len(seg)] = seg[:len(slot) - lead]
                    name = "%s__%.1fs__%s__%04d.wav" % (vowel, dur, singer, idx)
                    write_wav(os.path.join(out_dir, name), slot)
                    manifest.append([name, singer, vowel, vowel, vowel, "normal", "none", "0", "%.1fs" % dur,
                                     "%.3f" % LEAD_S, "%.3f" % SLOT_S])
                    idx += 1
        # ya: i-cut then a-cut (other tone of the same singer), 20 ms apart
        for singer in sorted(holdout):
            ci = by_singer_vowel.get((singer, "i"), [])
            ca = by_singer_vowel.get((singer, "a"), [])
            for k in range(min(per_vowel, len(ci), len(ca))):
                xi = load_48k(ci[k]["path"]); xa = load_48k(ca[(k + 1) % len(ca)]["path"])
                ai, bi = steady_bounds(xi); aa, ba = steady_bounds(xa)
                seg_i = xi[ai:ai + int(dur * SR)]
                seg_a = xa[aa:aa + int(dur * SR)]
                gap = np.zeros(int(0.02 * SR))
                both = np.concatenate([seg_i, gap, seg_a])
                slot = np.zeros(int(SLOT_S * SR))
                lead = int(LEAD_S * SR)
                slot[lead:lead + len(both)] = both[:len(slot) - lead]
                name = "ya__%.1fs__%s__%04d.wav" % (dur, singer, idx)
                write_wav(os.path.join(out_dir, name), slot)
                manifest.append([name, singer, "ya", "ya", "turn", "normal", "none", "0", "%.1fs" % dur,
                                 "%.3f" % LEAD_S, "%.3f" % SLOT_S])
                idx += 1
    with open(os.path.join(out_dir, "manifest.tsv"), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, delimiter="\t")
        w.writerow(["file", "voice", "kana", "expected_sound", "expected_commands", "level", "noise", "held", "dur",
                    "onset_s", "duration_s"])
        w.writerows(manifest)
    print("wrote", len(manifest), "clips to", out_dir)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["dataset", "clips"])
    ap.add_argument("root")
    ap.add_argument("out")
    ap.add_argument("--holdout", default="")
    ap.add_argument("--per-vowel", type=int, default=20)
    ap.add_argument("--seed", type=int, default=1)
    args = ap.parse_args()
    holdout = set(s for s in args.holdout.split(",") if s)
    if args.mode == "dataset":
        dataset(args.root, args.out, holdout)
    else:
        clips(args.root, args.out, holdout, args.per_vowel, args.seed)


if __name__ == "__main__":
    main()

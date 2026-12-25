#!/usr/bin/env python3
"""Evaluation clips from held-out speakers, for the game's real frame pipeline (tools/mic_harness/offline_check.gd
+ analyze.py).

Sources: Common Voice Japanese clips of speakers that are not in the training split (align_cv.py output).
  * single sounds: each a / i / u / e / o / n / shi is cut from running speech (the phone's CTC spike, +-40 ms).
    These are not deliberately shouted game sounds; the expected label is the cut's phone.
  * ya: an "i" cut followed directly by an "a" cut from another utterance of the same speaker (20 ms apart).
  * quiet / loud variants: the same cut x0.3 and x3 (clipped), so level is part of the test.
  * non-speech: silence, pink room noise, white hiss (expected: no sound at all).
  * ordinary speech: 4 s windows of whole utterances (expected: no sound; counts false triggers).

Writes 16-bit mono 48 kHz WAVs plus manifest.tsv in the mic_harness format. Audio is written only to the given
output directory (never committed).

Usage: make_eval_clips.py <split> <align.jsonl> <cv_split_dir> <tsv> <out_dir> [--per-class N] [--seed S]
"""
import argparse
import collections
import csv
import json
import os
import random
import sys
import wave

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_dataset import PHONE_CLASS, decode_48k  # noqa: E402

SR = 48000
LEAD_S = 0.4
SLOT_S = 4.2
SPIKE_PAD_S = 0.04
MIN_SPIKE_S = 0.02  # CTC spikes of i are often one or two frames; the cut adds SPIKE_PAD_S either side
# Expected commands as analyze.py reads them: name[:held] per command.
COMMANDS = {"a": "jump", "n": "big_jump", "e": "stop:held", "o": "crouch:held", "ya": "turn"}
HELD = {"e", "o"}
CLASS_LABEL = {1: "a", 2: "i", 3: "u", 4: "e", 5: "o", 6: "n", 7: "shi"}


def write_wav(path, x):
    pcm = np.clip(x, -1.0, 1.0)
    pcm = (pcm * 32767.0).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def pad(x, lead=LEAD_S, tail=LEAD_S):
    return np.concatenate([np.zeros(int(lead * SR)), x, np.zeros(int(tail * SR))])


def fit_slot(x):
    n = int(SLOT_S * SR)
    x = x[:n]
    return np.concatenate([x, np.zeros(n - len(x))])


def pink(n, rng, level_db):
    f = np.fft.rfftfreq(n, 1.0 / SR)
    f[0] = f[1]
    S = (f ** -0.5) * (rng.standard_normal(len(f)) + 1j * rng.standard_normal(len(f)))
    x = np.fft.irfft(S, n)
    x = x / (np.sqrt(np.mean(x ** 2)) + 1e-12)
    return x * 10 ** (level_db / 20)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("split")
    ap.add_argument("align")
    ap.add_argument("cv_dir")
    ap.add_argument("tsv")
    ap.add_argument("out_dir")
    ap.add_argument("--per-class", type=int, default=60)
    ap.add_argument("--seed", type=int, default=7)
    args = ap.parse_args()
    rng = np.random.default_rng(args.seed)
    py = random.Random(args.seed)
    os.makedirs(args.out_dir, exist_ok=True)

    speaker = {}
    for r in csv.DictReader(open(args.tsv, encoding="utf-8"), delimiter="\t", quoting=csv.QUOTE_NONE):
        speaker[r["path"]] = r["client_id"][:12]
    recs = [json.loads(line) for line in open(args.align, encoding="utf-8")]

    # Candidate cuts per class: (speaker, clip, t0, t1, phone index).
    pool = collections.defaultdict(list)
    for r in recs:
        spk = speaker.get(r["clip"], "?")
        ph = r["phones"]
        for idx, (p, _t0, _t1, _sc, s0, s1) in enumerate(ph):
            if p in ("I", "U", "sh") or PHONE_CLASS.get(p, 0) == 0:
                continue
            if s1 - s0 < MIN_SPIKE_S:
                continue
            cls = PHONE_CLASS[p]
            start = s0
            if p == "i" and idx > 0 and ph[idx - 1][0] == "sh":
                cls = 7  # shi: the fricative and its vowel together
                start = ph[idx - 1][4]
            pool[CLASS_LABEL[cls]].append((spk, r["clip"], max(0.0, start - SPIKE_PAD_S), s1 + SPIKE_PAD_S, idx))
    need = {c[1] for lab in pool for c in pool[lab]}
    recs_by_clip = {r["clip"]: r for r in recs}
    audio = {}
    for clip in sorted(need):
        audio[clip] = decode_48k(os.path.join(args.cv_dir, clip))

    def cut(c):
        _spk, clip, t0, t1, _idx = c
        return audio[clip][int(t0 * SR): int(t1 * SR)]

    rows = []

    def emit(name, expected, samples, level, noise, speaker_id, held):
        fname = "%s__%s__%s__%04d.wav" % (name, level, noise, len(rows))
        write_wav(os.path.join(args.out_dir, fname), fit_slot(pad(samples)))
        rows.append({"file": fname, "voice": speaker_id, "kana": name, "expected_sound": expected,
                     "expected_commands": COMMANDS.get(expected, "") if expected else "",
                     "level": level, "noise": noise, "held": "1" if held else "0",
                     "dur": "cut", "onset_s": "%.3f" % LEAD_S, "duration_s": "%.3f" % SLOT_S})

    def pick(lab, n):
        cands = pool[lab][:]
        py.shuffle(cands)
        seen = set()
        out = []
        for c in cands:  # one cut per speaker, so no speaker dominates a class
            if c[0] not in seen:
                out.append(c)
                seen.add(c[0])
            if len(out) >= n:
                break
        return out

    chosen = {}
    for lab in ["a", "i", "u", "e", "o", "n", "shi"]:
        chosen[lab] = pick(lab, args.per_class)
        for c in chosen[lab]:
            x = cut(c)
            emit(lab, lab, x, "normal", "none", c[0], lab in HELD)
            emit(lab, lab, np.clip(3.0 * x, -1, 1), "loud", "none", c[0], lab in HELD)
            emit(lab, lab, 0.3 * x, "quiet", "none", c[0], lab in HELD)

    # ya = i then a from the same speaker, in different utterances (the i is any plain i cut, not shi).
    by_spk_i = collections.defaultdict(list)
    by_spk_a = collections.defaultdict(list)
    for c in pool["i"]:
        if not _is_shi(recs_by_clip[c[1]], c[4]):
            by_spk_i[c[0]].append(c)
    for c in pool["a"]:
        by_spk_a[c[0]].append(c)
    speakers = [s for s in by_spk_i if by_spk_a.get(s) and any(c[1] != d[1] for c in by_spk_i[s] for d in by_spk_a[s])]
    py.shuffle(speakers)
    made = 0
    for s in speakers:
        if made >= args.per_class:
            break
        ci = py.choice(by_spk_i[s])
        cas = [d for d in by_spk_a[s] if d[1] != ci[1]]
        if not cas:
            continue
        ca = py.choice(cas)
        x = np.concatenate([cut(ci), np.zeros(int(0.02 * SR)), cut(ca)])
        emit("ya", "ya", x, "normal", "none", s, False)
        emit("ya", "ya", np.clip(3.0 * x, -1, 1), "loud", "none", s, False)
        made += 1

    # Non-speech: nothing may be emitted.
    emit("silence", "", np.zeros(int(3.5 * SR)), "none", "silence", "-", False)
    emit("room-40dB", "", pink(int(3.5 * SR), rng, -40.0), "none", "room", "-", False)
    emit("room-30dB", "", pink(int(3.5 * SR), rng, -30.0), "none", "room", "-", False)
    emit("hiss", "", rng.standard_normal(int(3.5 * SR)) * 10 ** (-35 / 20), "none", "hiss", "-", False)

    # Ordinary speech: 4 s of whole utterances. Any event here is a false trigger (expected empty).
    speech = [r for r in recs if r["phones"] and r["dur"] >= 2.0]
    py.shuffle(speech)
    for r in speech[: args.per_class * 2]:
        x = audio[r["clip"]] if r["clip"] in audio else decode_48k(os.path.join(args.cv_dir, r["clip"]))
        emit("speech", "", x[: int(4.0 * SR)], "normal", "speech", speaker.get(r["clip"], "?"), False)

    with open(os.path.join(args.out_dir, "manifest.tsv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()), delimiter="\t")
        w.writeheader()
        w.writerows(rows)
    counts = collections.Counter(r["expected_sound"] or "non-speech" for r in rows)
    print("wrote", len(rows), "clips to", args.out_dir, dict(counts))


def _is_shi(rec, idx):
    return idx > 0 and rec["phones"][idx - 1][0] == "sh"


if __name__ == "__main__":
    main()

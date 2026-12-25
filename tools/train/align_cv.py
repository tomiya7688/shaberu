#!/usr/bin/env python3
"""Phoneme-level forced alignment of Common Voice Japanese clips (training-data preparation).

For every clip: the sentence is turned into OpenJTalk phones with pyopenjtalk, then the CTC phoneme
recogniser prj-beatrice/japanese-hubert-base-phoneme-ctc-v4 (Apache-2.0) is force-aligned to that
phone sequence (torchaudio forced_align). Each phone gets a segment: from the midpoint between the
previous and its own CTC spike to the midpoint between its spike and the next one, so the segments
tile the utterance.

Output: one JSON line per clip: {"clip", "sentence", "dur", "phones": [[phone, t0, t1, score, s0, s1], ...]}
(times in seconds; t0/t1 = tiled segment, s0/s1 = CTC spike span). Audio is never written anywhere by this script; it only reads the clips.

Usage: align_cv.py <cv_split_dir> <tsv> <out.jsonl> [--limit N]
"""
import argparse
import csv
import json
import os
import subprocess
import sys
import time

import numpy as np
import pyopenjtalk
import torch
import torchaudio.functional as AF
from transformers import AutoModelForCTC

MODEL_ID = "prj-beatrice/japanese-hubert-base-phoneme-ctc-v4"
FRAME_S = 0.02  # HuBERT stride: 320 samples at 16 kHz


def decode_16k(path):
    out = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", "1", "-ar", "16000", "-"],
        capture_output=True, check=True).stdout
    return np.frombuffer(out, dtype=np.float32).copy()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("clip_dir")
    ap.add_argument("tsv")
    ap.add_argument("out")
    ap.add_argument("--limit", type=int, default=0)
    args = ap.parse_args()

    torch.set_num_threads(int(os.environ.get("ALIGN_THREADS", "4")))
    model = AutoModelForCTC.from_pretrained(MODEL_ID).eval()
    vocab = json.load(open(os.path.join(os.path.dirname(args.tsv), "vocab_ph.json")))
    rows = list(csv.DictReader(open(args.tsv, encoding="utf-8"), delimiter="\t", quoting=csv.QUOTE_NONE))
    if args.limit:
        rows = rows[: args.limit]

    done = set()
    if os.path.exists(args.out):
        for line in open(args.out, encoding="utf-8"):
            done.add(json.loads(line)["clip"])
    skipped = 0
    t_start = time.time()
    with open(args.out, "a", encoding="utf-8") as f:
        for n, r in enumerate(rows):
            clip = r["path"]
            if clip in done:
                continue
            phones = [p for p in pyopenjtalk.g2p(r["sentence"]).split()]
            if not phones or any(p not in vocab for p in phones):
                skipped += 1
                continue
            try:
                x = decode_16k(os.path.join(args.clip_dir, clip))
            except subprocess.CalledProcessError:
                skipped += 1
                continue
            if len(x) < 1600:
                skipped += 1
                continue
            wav = torch.from_numpy((x - x.mean()) / (x.std() + 1e-7))[None]
            with torch.no_grad():
                logits = model(wav).logits
            lp = torch.log_softmax(logits.float(), dim=-1)
            targets = torch.tensor([[vocab[p] for p in phones]], dtype=torch.int32)
            if lp.shape[1] < len(phones):
                skipped += 1
                continue
            try:
                ali, scores = AF.forced_align(lp, targets, blank=0)
            except RuntimeError:
                skipped += 1
                continue
            spans = AF.merge_tokens(ali[0], scores[0].exp())
            if len(spans) != len(phones):
                skipped += 1
                continue
            starts = [s.start * FRAME_S for s in spans]
            ends = [s.end * FRAME_S for s in spans]
            sc = [float(s.score) for s in spans]
            dur = len(x) / 16000.0
            # Segment boundaries: midpoint between one phone's spike end and the next one's spike start.
            bounds = [0.0]
            for i in range(len(phones) - 1):
                bounds.append(0.5 * (ends[i] + starts[i + 1]))
            bounds.append(dur)
            # [phone, segment start, segment end, CTC score, spike start, spike end] (seconds).
            # The spike span is where the recogniser places the phone; it is the core used for labels.
            out = [[p, round(bounds[i], 4), round(bounds[i + 1], 4), round(sc[i], 4),
                    round(starts[i], 4), round(ends[i], 4)] for i, p in enumerate(phones)]
            f.write(json.dumps({"clip": clip, "sentence": r["sentence"], "dur": round(dur, 3),
                                "phones": out}, ensure_ascii=False) + "\n")
            if n % 200 == 0:
                el = time.time() - t_start
                print(f"{n}/{len(rows)} skipped={skipped} {el:.0f}s", flush=True)
    print("done", args.out, "skipped", skipped, flush=True)


if __name__ == "__main__":
    main()

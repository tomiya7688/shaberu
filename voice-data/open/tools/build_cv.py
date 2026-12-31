#!/usr/bin/env python3
"""Cut vowel and moraic-nasal (n) segments from Common Voice Japanese clips using forced-alignment output.

Input:  open/align/{train,dev,test}.jsonl  (from tools/train/align_cv.py: per phone [phone, t0, t1, score, s0, s1])
        transcript_ja_{train,dev,test}.tsv   (client_id -> speaker, path -> clip)
Output: open/clips/cv_ja/<split>/<label>/<clip>_<k>.wav   16 kHz mono PCM16, segment plus context
        open/clips/cv_ja/cv_ja_segments.jsonl                 one JSON line per written segment

Labels: a i e o from OpenJTalk vowels; "n" from OpenJTalk moraic nasal "N" (not the consonant n).
Each segment = phone tile [t0, t1] (core) with CONTEXT seconds of audio on each side, clipped to the clip.
At most MAX_PER_CLIP segments per clip per label, chosen with a fixed seed, to keep speakers spread out.

Run with: python3 -I build_cv.py
Downloaded audio is only read (via ffmpeg); nothing is executed from the audio directories.
"""
import csv
import hashlib
import json
import os
import random
import struct
import subprocess
import wave

import numpy as np

D = "/home/user/voice-data"
OPEN = os.path.join(D, "open")
OUT = os.path.join(OPEN, "clips", "cv_ja")
SR = 16000
CONTEXT = 0.15          # seconds of context on each side of the tile
MAX_PER_CLIP = 2        # per label per clip
MIN_DUR, MAX_DUR = 0.03, 0.40
MIN_SCORE = 0.5
LABELS = {"a": "a", "i": "i", "e": "e", "o": "o", "N": "n"}
SPLIT_TSV = {"train": "transcript_ja_train.tsv", "dev": "transcript_ja_dev.tsv", "test": "transcript_ja_test.tsv"}
SPLIT_CV_DIR = {"train": "cv/train/ja_train_0", "dev": "cv/dev/ja_dev_0", "test": "cv/test/ja_test_0"}
LICENCE = "CC0-1.0"


def speaker_id(client_id):
    return "cvja-" + hashlib.sha256(client_id.encode("utf-8")).hexdigest()[:10]


def decode(path):
    out = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", path, "-f", "s16le", "-ac", "1", "-ar", str(SR), "-"],
        capture_output=True, check=True).stdout
    return np.frombuffer(out, dtype="<i2").copy()


def write_wav(path, pcm):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.astype("<i2").tobytes())


def main():
    rng = random.Random(20260101)
    os.makedirs(OUT, exist_ok=True)
    seg_list = os.path.join(OUT, "cv_ja_segments.jsonl")
    done = set()                      # clips already cut by an earlier run (incremental re-runs)
    if os.path.exists(seg_list):
        for line in open(seg_list, encoding="utf-8"):
            if line.strip():
                done.add(json.loads(line)["source_clip"])
    manifest = open(seg_list, "a", encoding="utf-8")
    counts = {}
    for split in ["train", "dev", "test"]:
        meta = {}
        with open(os.path.join(D, SPLIT_TSV[split]), encoding="utf-8") as f:
            for r in csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE):
                meta[r["path"]] = r["client_id"]
        align_path = os.path.join(OPEN, "align", split + ".jsonl")
        if not os.path.exists(align_path):
            continue
        lines = open(align_path, encoding="utf-8").read().splitlines()
        for line in lines:
            if not line.strip():
                continue
            rec = json.loads(line)
            clip = rec["clip"]
            if clip not in meta or clip in done:
                continue
            spk = speaker_id(meta[clip])
            cands = {}
            for ph, t0, t1, score, _s0, _s1 in rec["phones"]:
                if ph not in LABELS or score < MIN_SCORE:
                    continue
                dur = t1 - t0
                if dur < MIN_DUR or dur > MAX_DUR:
                    continue
                cands.setdefault(LABELS[ph], []).append((t0, t1, score))
            if not cands:
                continue
            pcm = None
            for label in sorted(cands):
                opts = cands[label]
                rng.shuffle(opts)
                for k, (t0, t1, score) in enumerate(opts[:MAX_PER_CLIP]):
                    if pcm is None:
                        pcm = decode(os.path.join(D, SPLIT_CV_DIR[split], clip))
                        total = len(pcm) / SR
                    a = max(0.0, t0 - CONTEXT)
                    b = min(total, t1 + CONTEXT)
                    seg = pcm[int(a * SR): int(b * SR)]
                    rel = f"clips/cv_ja/{split}/{label}/{clip[:-4]}_{k}.wav"
                    write_wav(os.path.join(OPEN, rel), seg)
                    counts[(split, label)] = counts.get((split, label), 0) + 1
                    row = {
                        "path": rel, "label": label, "speaker": spk, "split": split,
                        "source": "Common Voice Japanese 17.0 (fsicoli mirror)", "licence": LICENCE,
                        "domain": "speech", "source_clip": clip,
                        "core_start_s": round(t0 - a, 3), "core_end_s": round(t1 - a, 3),
                        "ctc_score": round(score, 4), "label_source": "forced alignment (prj-beatrice aligner; see docs/voice-model-data.md)",
                        "eval_only": False,
                    }
                    manifest.write(json.dumps(row, ensure_ascii=False) + "\n")
    manifest.close()
    for (split, label), n in sorted(counts.items()):
        print(split, label, n)


if __name__ == "__main__":
    main()

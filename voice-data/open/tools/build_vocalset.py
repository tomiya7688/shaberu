#!/usr/bin/env python3
"""Sustained sung vowels from VocalSet (long_tones), converted to 16 kHz mono PCM16 segments.

Input:  /home/user/voice-data/vocalset/long/FULL/<singer>/long_tones/<singer>_long_<style>_<vowel>.wav
        (VocalSet, Wilkins et al., ISMIR 2018, Zenodo 1442513, CC BY 4.0). Read only.
Output: open/clips/vocalset/<split>/<label>/<name>.wav and rows appended to open/manifest.csv via build_manifest.py

Held-out singers (split "test"): f3, f7, m2, m9 (20% of the 20 singers). This is the same held-out set the
existing v3 model used, so it is not used in training there. Vowel u is not one of the requested sounds and is skipped.
The first and last 0.3 s of each tone are dropped (onsets and releases).

Run with: python3 -I build_vocalset.py
"""
import glob
import json
import os
import subprocess
import wave

import numpy as np

SRC = "/home/user/voice-data/vocalset/long/FULL"
OPEN = "/home/user/voice-data/open"
OUT = os.path.join(OPEN, "clips", "vocalset")
SR = 16000
TRIM = 0.3
HELD_OUT = {"f3", "f7", "m2", "m9"}
VOWELS = {"a", "e", "i", "o"}
LICENCE = "CC-BY-4.0"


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
    rows = []
    for path in sorted(glob.glob(os.path.join(SRC, "*", "long_tones", "*", "*.wav"))):
        base = os.path.basename(path)[:-4]          # e.g. m10_long_messa_o
        singer, _long, style, vowel = base.split("_")
        if vowel not in VOWELS:
            continue
        split = "test" if singer in HELD_OUT else "train"
        pcm = decode(path)
        a = int(TRIM * SR)
        seg = pcm[a: len(pcm) - a]
        if len(seg) < SR * 0.5:
            continue
        rel = f"clips/vocalset/{split}/{vowel}/{base}.wav"
        write_wav(os.path.join(OPEN, rel), seg)
        rows.append({
            "path": rel, "label": vowel, "speaker": f"vocalset-{singer}", "split": split,
            "source": "VocalSet long_tones (Zenodo 1442513)", "licence": LICENCE,
            "domain": "singing (sustained, steady tone)", "source_clip": os.path.basename(path),
            "style": style, "dur_s": round(len(seg) / SR, 3),
            "label_source": "file name", "eval_only": False,
        })
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, "vocalset_segments.jsonl"), "w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
    print("vocalset rows", len(rows))


if __name__ == "__main__":
    main()

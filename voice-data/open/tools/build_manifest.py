#!/usr/bin/env python3
"""Merge segment lists into open/manifest.csv and print per-sound, per-split counts.

Reads: open/clips/cv_ja/cv_ja_segments.jsonl, open/clips/vocalset/vocalset_segments.jsonl
Writes: open/manifest.csv (path relative to open/, label, speaker, split, source, licence, domain, eval_only, ...)
        open/tools/manifest_stats.json (counts used for MANIFEST.md)
Run with: python3 -I build_manifest.py
"""
import csv
import json
import os
from collections import defaultdict

OPEN = "/home/user/voice-data/open"
SOURCES = [
    os.path.join(OPEN, "clips", "cv_ja", "cv_ja_segments.jsonl"),
    os.path.join(OPEN, "clips", "vocalset", "vocalset_segments.jsonl"),
]
COLS = ["path", "label", "speaker", "split", "source", "licence", "domain", "eval_only",
        "source_clip", "core_start_s", "core_end_s", "label_source"]


def main():
    rows = []
    for src in SOURCES:
        if not os.path.exists(src):
            continue
        for line in open(src, encoding="utf-8"):
            if line.strip():
                rows.append(json.loads(line))
    # every path must exist on disk
    rows = [r for r in rows if os.path.exists(os.path.join(OPEN, r["path"]))]
    with open(os.path.join(OPEN, "manifest.csv"), "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=COLS, extrasaction="ignore")
        w.writeheader()
        for r in rows:
            w.writerow(r)

    clips = defaultdict(int)
    spk = defaultdict(set)
    spk_split = defaultdict(set)
    src_of = {}
    for r in rows:
        key = (r["label"], r["split"], r["source"].split(" (")[0].split(" 17.0")[0])
        clips[key] += 1
        spk[(r["label"], r["source"].split(" (")[0].split(" 17.0")[0])].add(r["speaker"])
        spk_split[r["split"]].add(r["speaker"])
        src_of[r["source"].split(" (")[0].split(" 17.0")[0]] = (r["licence"], r["domain"])
    all_speakers = set(s for v in spk_split.values() for s in v)
    test_speakers = spk_split.get("test", set())
    stats = {
        "segments": len(rows),
        "speakers_total": len(all_speakers),
        "speakers_by_split": {k: len(v) for k, v in spk_split.items()},
        "heldout_speaker_share": round(len(test_speakers) / max(1, len(all_speakers)), 3),
        "clips": {f"{l}|{s}|{src}": n for (l, s, src), n in sorted(clips.items())},
        "speakers_by_label_source": {f"{l}|{src}": len(v) for (l, src), v in sorted(spk.items())},
        "sources": {k: {"licence": v[0], "domain": v[1]} for k, v in src_of.items()},
    }
    with open(os.path.join(OPEN, "tools", "manifest_stats.json"), "w", encoding="utf-8") as f:
        json.dump(stats, f, ensure_ascii=False, indent=1)
    print(json.dumps(stats, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Select Common Voice ja test clips: up to 30 speakers x 5 clips, convert mp3 -> 16 kHz wav,
write subset.tsv (file, speaker, transcript). Common Voice is CC0."""
import csv, os, random, subprocess, sys, collections
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import common  # noqa
CV = os.path.join(common.ROOT, "downloads", "commonvoice_ja")
OUT = os.path.join(CV, "wav16k"); os.makedirs(OUT, exist_ok=True)
rows = list(csv.DictReader(open(os.path.join(CV, "test.tsv"), encoding="utf-8"), delimiter="\t"))
by = collections.defaultdict(list)
for r in rows:
    if r["sentence"]:
        by[r["client_id"]].append(r)
spk = [k for k, v in by.items() if len(v) >= 5]
random.Random(0).shuffle(spk)
spk = spk[:30]
sel = []
for k in spk:
    cand = sorted(by[k], key=lambda r: r["path"])
    sel += [(k, r) for r in cand[:5]]
out_rows = []
for spid_i, (k, r) in enumerate(sel):
    src = os.path.join(CV, "raw", "ja_test_0", r["path"])
    name = "cv%03d_%s.wav" % (spk.index(k), os.path.splitext(r["path"])[0][-8:])
    dst = os.path.join(OUT, name)
    if not os.path.exists(dst):
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", src, "-ac", "1", "-ar", "16000", dst], check=True)
    out_rows.append((name, "spk%02d" % spk.index(k), r["sentence"]))
with open(os.path.join(CV, "subset.tsv"), "w", encoding="utf-8") as f:
    f.write("file\tspeaker\ttranscript\n")
    for x in out_rows: f.write("\t".join(x) + "\n")
print("speakers", len(spk), "clips", len(out_rows))

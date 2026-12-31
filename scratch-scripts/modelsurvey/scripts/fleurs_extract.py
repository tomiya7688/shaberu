#!/usr/bin/env python3
"""Extract FLEURS ja_jp test utterances (parquet) to 16 kHz wav + a TSV with transcript and IPA."""
import io, os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import common  # noqa
import pyarrow.parquet as pq
import soundfile as sf
import numpy as np
N = int(sys.argv[1]) if len(sys.argv) > 1 else 150
src = os.path.join(common.ROOT, "downloads", "fleurs", "test-0.parquet")
out_dir = os.path.join(common.ROOT, "downloads", "fleurs", "audio16k")
t = pq.read_table(src, columns=["id", "audio", "transcription"]).slice(0, N).to_pylist()
rows = []
for r in t:
    data, sr = sf.read(io.BytesIO(r["audio"]["bytes"]), dtype="float32")
    if data.ndim > 1: data = data.mean(1)
    if sr != 16000:
        raise SystemExit("unexpected sr %d" % sr)
    name = "f%05d.wav" % r["id"]
    sf.write(os.path.join(out_dir, name), data, 16000, subtype="PCM_16")
    ipa = subprocess.run(["espeak-ng", "-v", "ja", "-q", "--ipa=2", r["transcription"]],
                         capture_output=True, text=True).stdout.strip().replace("\n", " ")
    rows.append((name, round(len(data) / 16000, 3), r["transcription"], ipa))
with open(os.path.join(common.ROOT, "downloads", "fleurs", "subset.tsv"), "w", encoding="utf-8") as f:
    f.write("file\tdur_s\ttranscript\tipa\n")
    for row in rows: f.write("\t".join(map(str, row)) + "\n")
print("wrote", len(rows), "utterances; total audio %.1f min" % (sum(r[1] for r in rows) / 60))

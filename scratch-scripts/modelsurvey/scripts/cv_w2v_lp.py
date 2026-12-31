#!/usr/bin/env python3
"""Run the espeak-cv wav2vec2 once per FLEURS utterance and cache log-probs (for CTC alignment)."""
import os, sys, time, glob
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import common  # noqa
import numpy as np, torch, torch.nn.functional as F, soundfile as sf
from transformers import Wav2Vec2ForCTC
torch.set_num_threads(4)
MODEL = os.path.join(common.ROOT, "downloads", "w2v_espeak")
OUT = os.path.join(common.ROOT, "results", "cv_lp"); os.makedirs(OUT, exist_ok=True)
model = Wav2Vec2ForCTC.from_pretrained(MODEL, local_files_only=True).eval()
files = sorted(glob.glob(os.path.join(common.ROOT, "downloads", "commonvoice_ja", "wav16k", "*.wav")))
t0 = time.time()
for i, p in enumerate(files):
    a, sr = sf.read(p, dtype="float32"); assert sr == 16000
    x = (a - a.mean()) / np.sqrt(a.var() + 1e-7)
    with torch.inference_mode():
        lp = F.log_softmax(model(torch.from_numpy(x)[None]).logits[0], -1).numpy().astype(np.float16)
    np.save(os.path.join(OUT, os.path.basename(p).replace(".wav", ".npy")), lp)
    if i % 10 == 0: print(i, "%.0fs" % (time.time() - t0), flush=True)
print("done", len(files), "%.0fs" % (time.time() - t0), flush=True)

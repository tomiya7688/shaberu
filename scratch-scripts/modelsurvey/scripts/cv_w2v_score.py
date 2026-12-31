#!/usr/bin/env python3
"""Closed 8-way CTC scoring of Common Voice segments using cached utterance log-probs (in context).
For a segment [start,end] (s), frames [start/0.02 - 3, end/0.02 + 3] are scored against the same
pronunciation-variant targets as run_w2v_ctc.py. Reports overall, controls, and per-speaker spread."""
import json, os, sys, statistics, collections
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import common  # noqa
import numpy as np, torch, torch.nn.functional as F
sys.argv += []
from run_w2v_ctc import TARGETS  # noqa: E402  (same variants as the TTS run)
vocab = json.load(open(os.path.join(common.ROOT, "downloads", "w2v_espeak", "vocab.json"), encoding="utf-8"))
blank = vocab["<pad>"]
segs = json.load(open(os.path.join(common.ROOT, "results", "cv_segments.json"), encoding="utf-8"))
res = []
for s in segs:
    lpf = os.path.join(common.ROOT, "results", "cv_lp", s["utt"].replace(".wav", ".npy"))
    if not os.path.exists(lpf):
        continue
    lp = torch.from_numpy(np.load(lpf).astype(np.float32))
    a = max(0, int(s["start_s"] / 0.02) - 3); b = min(lp.shape[0], int(s["end_s"] / 0.02) + 4)
    seg = lp[a:b]
    nll = {}
    for lab, variants in TARGETS.items():
        best = None
        for toks in variants:
            tgt = torch.tensor([[vocab[t] for t in toks]])
            l = float(F.ctc_loss(seg.unsqueeze(1), tgt, torch.tensor([seg.shape[0]]), torch.tensor([len(toks)]),
                                 blank=blank, reduction="sum", zero_infinity=True))
            best = l if best is None else min(best, l)
        nll[lab] = best
    pred = min(nll, key=nll.get)
    res.append({"file": s["file"], "voice": s["speaker"], "speaker": s["speaker"], "expected": s["expected_sound"],
                "pred": pred, "text": pred, "held": "0", "lat": None})
json.dump(res, open(os.path.join(common.ROOT, "results", "cv_w2v_inctx.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print(common.fmt_summary(common.score(res)))
ctrl = [x for x in res if x["expected"] in common.CONTROLS]
print("CONTROLS: %d/%d = %.1f%%" % (sum(x["pred"] == x["expected"] for x in ctrl), len(ctrl), 100 * sum(x["pred"] == x["expected"] for x in ctrl) / max(1, len(ctrl))))
per = collections.defaultdict(list)
for x in ctrl: per[x["speaker"]].append(x["pred"] == x["expected"])
accs = sorted(100 * sum(v) / len(v) for v in per.values() if len(v) >= 3)
if accs:
    print("per-speaker control accuracy (speakers with >=3 segs, n=%d): median %.1f%%, min %.1f%%, max %.1f%%" % (len(accs), statistics.median(accs), accs[0], accs[-1]))

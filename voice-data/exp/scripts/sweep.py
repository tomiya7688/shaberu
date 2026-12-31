#!/usr/bin/env python3
"""Second-stage rejection sweep on a saved MLP: confidence threshold tau and an onset-context gate.

Usage: sweep.py <tag> <variant>   (tag = name of mlp_<tag>.pt; variant = base | vtln | base+vtln)
Confidence: a sound label is kept only when its softmax probability >= tau, otherwise the frame is reject.
Onset gate: an onset is kept only when its 30 ms-frame log energy exceeds the largest energy of the preceding
GATE_FRAMES frames (150 ms) by at least `gate` dB. Isolated sounds after silence pass; sounds inside speech are dropped.
"""
import json
import sys

import numpy as np

sys.path.insert(0, "/tmp/claude-0/s/980649075994/scratchpad/exp")
import common as C  # noqa: E402

tag, variant = sys.argv[1], sys.argv[2]
ck = np.load(f"{C.EXP}/mlp_{tag}.npz", allow_pickle=False)
layers = [(ck[f"w{i}"], ck[f"b{i}"]) for i in range(int(ck["n_layers"]))]
fn = C.make_fn(layers, ck["mean"], ck["std"])

R = None
if "vtln" in variant:
    z = np.load(f"{C.EXP}/train_P.npz")
    Ptr, u = z["P"], z["utt"]
    change = np.r_[True, u[1:] != u[:-1]]
    starts = np.flatnonzero(change)
    ends = np.r_[starts[1:], len(u)]
    R = C.vtln_reference([Ptr[s:e] for s, e in zip(starts, ends)])
    del Ptr


def feat(P):
    parts = []
    if "base" in variant:
        parts.append(C.base_feats(P))
    if "vtln" in variant:
        parts.append(C.vtln_feats(P, R))
    return np.concatenate(parts, axis=1)


sets = C.load_eval()
GATE_FRAMES = 5


_RMS = np.load(f"{C.EXP}/eval_rms.npz")


def clip_out(P10, r):
    X = feat(P10)
    p = fn(X, np.zeros(len(X), dtype=np.int32))[0::3]
    E = np.log(np.maximum(P10.astype(np.float64).sum(1), 1e-10))[0::3]
    rms = _RMS[C.tag_of(r)][: len(p)]
    p = p.copy()
    p[rms < 0.01] = 0.0
    p[rms < 0.01, 0] = 1.0  # silence: reject (VoiceInput MIN_RMS)
    return p, E


cache = {}
for tg, clips in sets.items():
    cache[tg] = [(r, *clip_out(P, r)) for r, P in clips]


def score(tau, gate_db):
    out = {}
    for tg in ["m_final", "test"]:
        corr = tot = 0
        for r, p, E in cache[tg]:
            exp = r["expected_sound"]
            if exp not in C.SOUND_IDX:
                continue
            lbl = p.argmax(1)
            lbl = np.where((p[np.arange(len(p)), lbl] >= tau) | (lbl == 0), lbl, 0)
            lbl = np.where(lbl == 0, 0, lbl)
            pr = C.events_from_labels(lbl)
            pr = [(t, k) for t, k in pr if _gate_ok(E, t, gate_db, lbl)]
            first = C.CLASS_NAMES[pr[0][1]] if pr else "none"
            corr += first == exp
            tot += 1
        out[tg] = corr / max(tot, 1)
    n_ev = 0
    for r, p, E in cache["m_testspeech"]:
        lbl = p.argmax(1)
        lbl = np.where((p[np.arange(len(p)), lbl] >= tau) | (lbl == 0), lbl, 0)
        pr = [(t, k) for t, k in C.events_from_labels(lbl) if _gate_ok(E, t, gate_db, lbl)]
        n_ev += len(pr)
    out["speech_fp_per_s"] = n_ev / (len(cache["m_testspeech"]) * 4.2)
    return out


def _gate_ok(E, t, gate_db, lbl=None):
    """Onset t (debounced, so the sound began ~2 frames earlier). Context = the loudest frame 150-300 ms before the
    onset; attack = the loudest frame within 60 ms of the onset. Keep the onset when attack - context >= gate_db."""
    if gate_db <= 0:
        return True
    lo, hi = max(0, t - 10), max(0, t - 5)
    if hi <= lo:
        return True
    attack = E[max(0, t - 2): t + 3].max()
    return (attack - E[lo:hi].max()) >= gate_db * np.log(10.0) / 10.0


rows = []
for tau in [0.0, 0.3, 0.4, 0.5, 0.6]:
    for gate in [0, 6, 10]:
        s = score(tau, gate)
        rows.append({"tau": tau, "gate_db": gate, **{k: round(v, 4) for k, v in s.items()}})
        print(json.dumps(rows[-1]), flush=True)
json.dump(rows, open(f"{C.EXP}/sweep_{tag}.json", "w"), indent=1)

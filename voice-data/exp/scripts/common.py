#!/usr/bin/env python3
"""Shared pieces for the offline experiments: feature variants, the event proxy and the scoring.

Feature variants are computed from cached 10 ms-hop power spectra (pspec.py). Context lags are the game's 30 ms frames
(3 hops of 10 ms each), as in train.py. Event scoring mirrors VoiceInput.push_frame (debounce 2, dropout 3); it does
not model the ya composite, so ya clips are excluded.
"""
import csv
import json
import os
import sys

import numpy as np
from scipy.ndimage import maximum_filter1d  # noqa: F401  (kept for reference)

TRAIN_DIR = "/home/user/voice-game/.worktrees/model/tools/train"
sys.path.insert(0, TRAIN_DIR)
import features as F  # noqa: E402
import train as T  # noqa: E402

EXP = "/home/user/voice-data/exp"
DATA = "/home/user/voice-data"
CLASS_NAMES = ["reject", "a", "i", "u", "e", "o", "n", "shi"]
SOUND_IDX = {"a": 1, "i": 2, "u": 3, "e": 4, "o": 5, "n": 6, "shi": 7}
HOP_PER_STEP = 3
# Training (train.py) uses lags F.CONTEXT in 30 ms steps: 0,9,18,27,36 hops = 0..360 ms (sparse).
# The game (neural_classifier.gd) keeps the newest consecutive 30 ms frames: 0,3,6,9,12 hops = 0..120 ms.
# CTX_MODE selects which one the proxy uses: "train" (sparse, as trained) or "game" (consecutive, as shipped).
CTX_MODE = os.environ.get("CTX_MODE", "train")
LAGS_HOPS = [HOP_PER_STEP * l for l in F.CONTEXT] if CTX_MODE == "train" else [HOP_PER_STEP * i for i in range(5)]

_MEL_CACHE = {}


def mel_matrix_warp(alpha):
    """Mel filterbank with its frequency edges scaled by alpha (a vocal-tract-length warp of the spectrum)."""
    key = round(float(alpha), 6)
    if key in _MEL_CACHE:
        return _MEL_CACHE[key]
    m_lo, m_hi = F._hz_to_mel(F.F_LO), F._hz_to_mel(F.F_HI)
    pts = np.array([F._mel_to_hz(m_lo + (m_hi - m_lo) * i / (F.N_MEL + 1)) for i in range(F.N_MEL + 2)]) * alpha
    W = np.zeros((F.N_MEL, F.NBINS))
    f = np.arange(F.NBINS) * F.RATE / F.NFFT
    for m in range(F.N_MEL):
        lo, mid, hi = pts[m], pts[m + 1], pts[m + 2]
        up = (f > lo) & (f < mid)
        down = (f >= mid) & (f < hi)
        W[m, up] = (f[up] - lo) / (mid - lo)
        W[m, down] = (hi - f[down]) / (hi - mid)
    _MEL_CACHE[key] = W
    return W


def base_feats(P):
    """The shipped 25-dim feature (mean-removed log-mel + log energy)."""
    lm = np.log(np.maximum(P.astype(np.float64) @ F._consts()[0].T, 1e-10))
    mean = lm.mean(axis=1, keepdims=True)
    return np.concatenate([lm - mean, mean], axis=1).astype(np.float32)


def lm_stack(P, alphas):
    """Mean-removed log-mel for each warp factor: list of (N, 24) arrays, and the per-frame mean (N, K)."""
    out, means = [], []
    Pd = P.astype(np.float64)
    for a in alphas:
        lm = np.log(np.maximum(Pd @ mel_matrix_warp(a).T, 1e-10))
        m = lm.mean(axis=1, keepdims=True)
        out.append(lm - m)
        means.append(m[:, 0])
    return out, means


ALPHAS = np.exp(np.linspace(np.log(0.88), np.log(1.12), 9))
ALPHA_MID = int(np.argmin(np.abs(np.log(ALPHAS))))


def voiced_mask(P, floor_hops=45, db=20.0):
    """Causal voicing: frame energy at least `db` dB above the trailing noise floor (minimum over the last 1.5 s)."""
    from numpy.lib.stride_tricks import sliding_window_view
    E = np.log(np.maximum(P.astype(np.float64).sum(axis=1), 1e-10))
    padded = np.concatenate([np.full(floor_hops - 1, np.inf), E])
    floor = sliding_window_view(padded, floor_hops).min(axis=1)
    return (E > floor + db * np.log(10.0) / 10.0).astype(np.float64)


def vtln_reference(Ps_voiced):
    """Average mean-removed log-mel shape of the training speech (alpha = 1). Ps_voiced: list of P arrays."""
    acc = np.zeros(F.N_MEL)
    n = 0
    for P in Ps_voiced:
        v = voiced_mask(P) > 0
        lmr, _ = lm_stack(P[v], [1.0])
        acc += lmr[0].sum(axis=0)
        n += lmr[0].shape[0]
    return acc / max(n, 1)


def vtln_feats(P, R, window=int(os.environ.get("VTLN_WIN", "30"))):
    """Causal per-window warp choice. For each hop t, pick the warp whose voiced log-mel shapes over the last `window`
    hops (300 ms) lie closest to the reference R. Returns (N, 25): warped mean-removed log-mel + log energy."""
    N = P.shape[0]
    lmr, means = lm_stack(P, ALPHAS)
    v = voiced_mask(P)
    R2 = float(R @ R)
    costs = []
    for k in range(len(ALPHAS)):
        z = lmr[k]
        d = (z * z).sum(axis=1) - 2.0 * (z @ R) + R2  # squared distance to R, per frame
        s = np.concatenate([[0.0], np.cumsum(v * d)])
        cnt = np.concatenate([[0.0], np.cumsum(v)])
        idx = np.arange(N) + 1
        lo = np.maximum(idx - window, 0)
        costs.append(np.stack([s[idx] - s[lo], cnt[idx] - cnt[lo]], axis=1))
    cost = np.stack([c[:, 0] for c in costs], axis=1)  # (N, K)
    cnt = costs[0][:, 1]
    best = np.argmin(cost, axis=1)
    best[cnt < 3] = ALPHA_MID
    out = np.zeros((N, F.FEAT_DIM), dtype=np.float32)
    means_arr = np.stack(means, axis=1)
    rows = np.arange(N)
    stacked = np.stack(lmr, axis=1)  # (N, K, 24)
    out[:, :F.N_MEL] = stacked[rows, best]
    out[:, F.N_MEL] = means_arr[rows, best]
    return out


def context_stack(X, utt):
    """Rows of the five-lag context (game order), clipped at each utterance start. X: (N, D) -> (N, 5D)."""
    ctx = []
    idx = np.arange(len(utt))
    change = np.r_[True, utt[1:] != utt[:-1]]
    starts = np.flatnonzero(change)
    start = starts[np.cumsum(change) - 1]
    for lag in LAGS_HOPS:
        ctx.append(X[np.maximum(idx - lag, start)])
    return np.concatenate(ctx, axis=1)


def predict_probs(model_fn, X, utt, batch=200000):
    out = []
    for s in range(0, len(X), batch):
        xs = context_stack(X[s:s + batch], utt[s:s + batch])
        out.append(model_fn(xs))
    return np.concatenate(out)


def load_json_model(path):
    """Returns fn(X_raw, utt) -> probs for a shipped model.json (normalisation then the game's five-lag context)."""
    d = json.load(open(path, encoding="utf-8"))
    mean = np.array(d["mean"], dtype=np.float32)
    std = np.array(d["std"], dtype=np.float32)
    layers = [(np.array(l["w"], dtype=np.float32).reshape(l["out"], l["in"]), np.array(l["b"], dtype=np.float32))
              for l in d["layers"]]
    return make_fn(layers, mean, std)


def make_fn(layers, mean, std):
    def fn(X_raw, utt):
        Xn = ((X_raw - mean) / std).astype(np.float32)
        x = context_stack(Xn, utt)
        for i, (w, b) in enumerate(layers):
            x = x @ w.T + b
            if i < len(layers) - 1:
                x = np.maximum(x, 0)
        x = x - x.max(axis=1, keepdims=True)
        p = np.exp(x)
        return p / p.sum(axis=1, keepdims=True)
    return fn


def events_from_labels(lbl, debounce=2, dropout=3):
    """Mirror of VoiceInput.push_frame for sound onsets. lbl: per-frame class index (0 = reject).
    Returns list of (frame index of onset, class index)."""
    pending, pc, stable, miss = -1, 0, -1, 0
    presses = []
    for t, l in enumerate(lbl):
        l = int(l)
        if l == pending:
            pc += 1
        else:
            pending, pc = l, 1
        if stable != -1:
            miss = 0 if l == stable else miss + 1
        if pending > 0 and pc >= debounce and pending != stable:
            stable, miss = pending, 0
            presses.append((t - pc + 1, pending))
        elif stable > 0 and miss >= dropout:
            stable = -1
    return presses


def load_eval():
    z = np.load(os.path.join(EXP, "eval_P.npz"))
    sets = {}
    for tag in ["test", "m_final", "m_testspeech"]:
        d = os.path.join(DATA, "eval", tag)
        man = list(csv.DictReader(open(os.path.join(d, "manifest.tsv"), encoding="utf-8"), delimiter="\t"))
        clips = []
        for r in man:
            r["_set"] = tag
            P = z[tag + "__" + r["file"].replace("/", "__")]
            clips.append((r, P))
        sets[tag] = clips
    return sets


def frames_30ms(P10):
    """The game's cadence: 30 ms frames at a 30 ms hop, i.e. every third 10 ms hop starting at the clip start."""
    return P10[0::HOP_PER_STEP]


def score_model(probs_fn, sets, clip_secs=4.2):
    """probs_fn(P_frames_30ms_features_provider) is replaced by a per-clip classifier: see run_eval."""
    raise NotImplementedError


def tag_of(r):
    return r.get("_set", "") + "__" + r["file"].replace("/", "__")


def run_eval(X_of_clip, probs_of_clip_model, sets, label=""):
    """X_of_clip(P) -> (N10, D) features for one clip; probs_of_clip_model(Xc, utt) -> (n, 8) probs.
    Scores at the game's 30 ms cadence. Returns a dict of metrics."""
    res = {}
    # sustained vowels, first press, excluding ya
    corr = tot = 0
    per = {}
    for r, P in sets["m_final"]:
        exp = r["expected_sound"]
        if exp not in SOUND_IDX:
            continue
        lbl = _clip_labels(X_of_clip, probs_of_clip_model, P, key=tag_of(r))
        pr = events_from_labels(lbl)
        first = CLASS_NAMES[pr[0][1]] if pr else "none"
        ok = first == exp
        corr += ok
        tot += 1
        per.setdefault(exp, [0, 0])
        per[exp][0] += ok
        per[exp][1] += 1
    res["sustained_acc"] = corr / max(tot, 1)
    res["sustained_per"] = {k: round(v[0] / v[1], 3) for k, v in per.items()}
    # CV held-out single sounds (speech chunks), first press, excluding ya
    corr = tot = 0
    per = {}
    for r, P in sets["test"]:
        exp = r["expected_sound"]
        if exp not in SOUND_IDX:
            continue
        lbl = _clip_labels(X_of_clip, probs_of_clip_model, P, key=tag_of(r))
        pr = events_from_labels(lbl)
        first = CLASS_NAMES[pr[0][1]] if pr else "none"
        ok = first == exp
        corr += ok
        tot += 1
        per.setdefault(exp, [0, 0])
        per[exp][0] += ok
        per[exp][1] += 1
    res["cv_acc"] = corr / max(tot, 1)
    res["cv_per"] = {k: round(v[0] / v[1], 3) for k, v in per.items()}
    # speech false presses, events per second (all clips in m_testspeech, 4.2 s each)
    n_events = 0
    n_clip_fp = 0
    secs = 0.0
    for r, P in sets["m_testspeech"]:
        lbl = _clip_labels(X_of_clip, probs_of_clip_model, P, key=tag_of(r))
        pr = events_from_labels(lbl)
        n_events += len(pr)
        n_clip_fp += int(len(pr) > 0)
        secs += 4.2
    res["speech_fp_per_s"] = n_events / secs
    res["speech_clips_with_fp"] = n_clip_fp
    return res


_RMS = None
RMS_GATE = os.environ.get("RMS_GATE", "1") == "1"


def _clip_labels(X_of_clip, probs_of_clip_model, P10, key=None):
    global _RMS
    Xc = X_of_clip(P10)
    utt = np.zeros(len(Xc), dtype=np.int32)
    pr = probs_of_clip_model(Xc, utt)
    lbl = np.argmax(pr, axis=1)
    # game cadence: 30 ms frames = every third hop starting at 0
    lbl = lbl[0::HOP_PER_STEP]
    if RMS_GATE and key is not None:
        if _RMS is None:
            _RMS = np.load(EXP + "/eval_rms.npz")
        rms = _RMS[key][: len(lbl)]
        lbl = np.where(rms < 0.01, 0, lbl)  # VoiceInput: frames quieter than MIN_RMS are silence
    return lbl

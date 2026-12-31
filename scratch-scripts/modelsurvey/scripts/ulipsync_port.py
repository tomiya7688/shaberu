#!/usr/bin/env python3
"""Python port of uLipSync (hecomi/uLipSync, MIT) runtime vowel classifier, from
Assets/uLipSync/Runtime/Core/{LipSyncJob,Algorithm,Profile}.cs at the cloned commit.

Pipeline per 1024-sample window (16 kHz): RMS volume; pre-emphasis 0.97; Hamming; normalise to
max |x| = 1; FFT magnitude; 30-band mel filterbank (Unity formula); 10*log10 (clamped at 1e-10);
naive DCT; MFCC = cepstrum[1..12]; compare with every profile entry (cosine similarity ^100,
compareMethod=2 in the profile asset, no standardisation); phoneme = argmax.
Silence gate: uLipSync's normalised volume = (log10(rms) - (-2.5)) / 1.0, clamped to 0..1; > 0 = speech.

Profile: the shipped Unity-chan calibration profile (Samples/00. Common/Profiles/uLipSync-Profile-UnityChan.asset),
39 calibration entries named A I U E O N S, each a list of 12-value MFCC vectors (averaged per entry).
"""
import math
import os
import re
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import common  # noqa: E402

PROFILE = os.path.join(common.ROOT, "downloads", "ulipsync", "repo", "Assets", "uLipSync", "Samples",
                       "00. Common", "Profiles", "uLipSync-Profile-UnityChan.asset")
N = 1024
SR = 16000
MEL_DIV = 30
MFCC_NUM = 12
EPS = 1e-10


def load_profile(path=PROFILE):
    names, templates = [], []
    cur_name, cur_arrays, in_arr = None, [], False
    for line in open(path, encoding="utf-8"):
        m = re.match(r"^  - name: (\S+)", line)
        if m:
            if cur_name is not None:
                names.append(cur_name); templates.append(np.mean(cur_arrays, axis=0))
            cur_name, cur_arrays = m.group(1), []
            continue
        if cur_name is None:
            continue
        if re.match(r"^\s+- array:", line):
            cur_arrays.append([]); continue
        m = re.match(r"^\s{6}- (-?[\d.]+(?:e-?\d+)?)\s*$", line)
        if m and cur_arrays:
            cur_arrays[-1].append(float(m.group(1)))
    if cur_name is not None:
        names.append(cur_name); templates.append(np.mean(cur_arrays, axis=0))
    tpl = np.array(templates)
    assert tpl.shape[1] == MFCC_NUM, tpl.shape
    return names, tpl


def _to_mel(hz):
    return 1127.0 * math.log(hz / 700.0 + 1.0)


def _to_hz(mel):
    return 700.0 * (math.exp(mel / 1127.0) - 1.0)


def _mel_filter_matrix(n_fft=N, sr=SR, mel_div=MEL_DIV):
    """Matrix W (mel_div x n_fft//2 + 1 values used) reproducing Algorithm.MelFilterBank."""
    f_max = sr / 2.0
    mel_max = _to_mel(f_max)
    n_max = n_fft // 2
    df = f_max / n_max
    d_mel = mel_max / (mel_div + 1)
    W = np.zeros((mel_div, n_max + 1))
    for n in range(mel_div):
        mb, mc, me = d_mel * n, d_mel * (n + 1), d_mel * (n + 2)
        fb, fc, fe = _to_hz(mb), _to_hz(mc), _to_hz(me)
        ib = math.ceil(fb / df); ic = round(fc / df); ie = math.floor(fe / df)
        for i in range(ib + 1, ie + 1):
            f = df * i
            a = (f - fb) / (fc - fb) if i < ic else (fe - f) / (fe - fc)
            a /= (fe - fb) * 0.5
            W[n, i] = a
    return W


_W = _mel_filter_matrix()
_HAM = 0.54 - 0.46 * np.cos(2.0 * np.pi * (np.arange(N) / (N - 1)))
_DCT = np.array([[math.cos((j + 0.5) * i * math.pi / MEL_DIV) for j in range(MEL_DIV)]
                 for i in range(MEL_DIV)])


def window_features(x):
    """x: 1024 float samples at 16 kHz. Returns (rms, mfcc[12])."""
    rms = float(np.sqrt(np.mean(x.astype(np.float64) ** 2)))
    d = x.astype(np.float64).copy()
    d[1:] = d[1:] - 0.97 * d[:-1]          # pre-emphasis (uses unmodified previous sample)
    d *= _HAM
    mx = np.max(np.abs(d))
    if mx >= 1.1920929e-07:
        d *= 1.0 / mx
    spec = np.abs(np.fft.fft(d))           # magnitude, as Algorithm.FFT
    mel = _W @ spec[: N // 2 + 1]
    db = 10.0 * np.log10(np.maximum(mel, EPS))
    ceps = _DCT @ db
    return rms, ceps[1: MFCC_NUM + 1]


def cosine_pow100(x, tpl):
    """CosineSimilarity score as in LipSyncJob: max(cos,0)^100, per profile entry."""
    num = tpl @ x
    den = np.linalg.norm(tpl, axis=1) * np.linalg.norm(x)
    cos = np.where(den > 0, num / np.maximum(den, 1e-12), 0.0)
    return np.maximum(cos, 0.0) ** 100.0


def classify_stream(audio16, names, tpl, hop=160, max_t=1.0, onset=0.5):
    """Yield (t_end_s, speech_gate, phoneme_name) for windows ending every `hop` samples up to max_t."""
    out = []
    for end in range(N, min(len(audio16), int((onset + max_t) * SR)) + 1, hop):
        rms, mf = window_features(audio16[end - N: end])
        vol = (math.log10(max(rms, 1e-12)) - (-2.5)) / (-1.5 - (-2.5))
        gate = vol > 0.0
        if gate:
            sc = cosine_pow100(mf, tpl)
            name = names[int(np.argmax(sc))]
        else:
            name = ""
        out.append((end / SR, gate, name))
    return out


# uLipSync phoneme name -> our label (uLipSync has no y/ya class; S is a sibilant -> shi, N -> n)
TO_LABEL = {"A": "a", "I": "i", "U": "u", "E": "e", "O": "o", "N": "n", "S": "shi"}


def decide(frames, onset, window_s=0.6):
    """Clip decision = majority label over gated frames in [onset, onset+window_s]."""
    counts = {}
    for t, gate, name in frames:
        if gate and onset <= t <= onset + window_s:
            lab = TO_LABEL.get(name, "?")
            counts[lab] = counts.get(lab, 0) + 1
    if not counts:
        return ""
    return max(counts.items(), key=lambda kv: kv[1])[0]


def first_correct_latency(frames, onset, expected):
    for t, gate, name in frames:
        if gate and TO_LABEL.get(name) == expected and t >= onset:
            return round(t - onset, 3)
    return None


def main():
    import json
    import time
    import soundfile as sf
    names, tpl = load_profile()
    print("profile entries:", len(names), "names:", sorted(set(names)))
    which = sys.argv[1] if len(sys.argv) > 1 else "tts"
    if which == "tts":
        rows = [r for r in common.load_manifest() if r["file"]]
        base = common.CLIPS16
    elif which == "cv":
        rows = json.load(open(os.path.join(common.ROOT, "results", "cv_segments.json"), encoding="utf-8"))
        base = os.path.join(common.ROOT, "downloads", "commonvoice_ja", "seg16k")
    else:
        rows = json.load(open(os.path.join(common.ROOT, "results", "fleurs_segments.json"), encoding="utf-8"))
        base = os.path.join(common.ROOT, "downloads", "fleurs", "seg16k")
    res = []
    t0 = time.process_time()
    for r in rows:
        a, sr = sf.read(os.path.join(base, r["file"]), dtype="float32")
        onset = float(r["onset_s"]) if "onset_s" in r and r["onset_s"] else 0.5
        frames = classify_stream(a, names, tpl, onset=onset)
        exp = r["expected_sound"] if "expected_sound" in r else r["expected"]
        pred = decide(frames, onset)
        lat = first_correct_latency(frames, onset, exp) if exp else None
        res.append({"file": r["file"], "voice": r.get("speaker", r.get("voice", "")), "speaker": r.get("speaker", ""), "expected": exp, "pred": pred,
                    "text": pred, "lat": lat, "kana": r.get("kana", ""), "held": r.get("held", "0"),
                    "dur": r.get("dur", ""), "level": r.get("level", ""), "noise": r.get("noise", "")})
    cpu = time.process_time() - t0
    out_name = "ulipsync_%s.json" % which
    json.dump(res, open(os.path.join(common.ROOT, "results", out_name), "w", encoding="utf-8"),
              ensure_ascii=False, indent=1)
    s = common.score(res)
    print(common.fmt_summary(s))
    ctrl = [x for x in res if x["expected"] in common.CONTROLS]
    hit = sum(1 for x in ctrl if x["pred"] == x["expected"])
    print("  CONTROLS a,n,o,e,ya: %d/%d = %.1f%%" % (hit, len(ctrl), 100.0 * hit / max(1, len(ctrl))))
    lats = sorted(x["lat"] for x in res if x["lat"] is not None and x["expected"] in common.CONTROLS)
    if lats:
        print("  first-correct latency (controls): n=%d median=%.2fs p90=%.2fs" % (
            len(lats), lats[len(lats) // 2], lats[int(len(lats) * .9)]))
    print("  CPU total %.2fs for %d clips = %.1f ms/clip" % (cpu, len(res), 1000 * cpu / max(1, len(res))))


if __name__ == "__main__":
    main()

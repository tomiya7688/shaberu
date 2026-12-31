"""Build the synthetic held-vowel / nasal dataset.

Methods
  tts_direct        raw TTS source clip (trimmed, duration as generated)
  world_shift       WORLD analysis of a TTS source -> f0 ratio, vocal-tract (formant) warp,
                    time stretch to 0.2-1.5 s, style (normal / breathy / shout / loud)
  open_n_world      nasal source frames followed by a vowel source frames (same voice), i.e.
                    a nasal murmur that opens into a vowel
  formant_synth     pure numpy glottal-pulse + cascade-formant synthesis, random voice
                    (type, f0, vocal-tract scale), formants drawn from Japanese vowel ranges
Augmentations (any method): room reverb, additive noise (white/pink/hum), phone-mic band limit
+ 8-bit mu-law, random output level.

Output: /home/user/voice-data/synth/wav/<split>/<label>/<clip_id>.wav   (16 kHz, mono, PCM16)
        /home/user/voice-data/synth/manifest.csv
Run:    /home/user/voice-data/venv/bin/python -I make_dataset.py
"""
import csv
import json
import math
import os
import random

import numpy as np
import pyworld as pw
import soundfile as sf
from scipy.interpolate import interp1d
from scipy.signal import butter, fftconvolve, iirnotch, lfilter, sosfilt, tf2sos

FS = 16000
FP = 5.0  # WORLD frame period, ms
OUT = "/home/user/voice-data/synth"
SRC = "/home/user/voice-data/work/src"
LABELS = ["a", "e", "i", "o", "n"]
VOWELS = ["a", "e", "i", "o"]

# Target clips per label (approximate; actual counts are reported by the script)
WORLD_PER_LABEL = 420
FS_PER_LABEL = 560
OPEN_N = 220

# Japanese vowel formant ranges (Hz, adult-male-like centre), approximate published values.
VOWEL_F = {
    "a": {"F1": (700, 900), "F2": (1150, 1450), "F3": (2500, 2900)},
    "e": {"F1": (420, 560), "F2": (1800, 2200), "F3": (2500, 3000)},
    "i": {"F1": (250, 350), "F2": (2100, 2500), "F3": (2900, 3300)},
    "o": {"F1": (400, 560), "F2": (750, 1000), "F3": (2300, 2700)},
}
# Nasal: murmur resonance, anti-resonance (zero) and F2 locus
NASAL_F = {
    "n": {"murmur": (240, 300), "zero": (1300, 1900), "F2": (1500, 1900)},
    "m": {"murmur": (220, 280), "zero": (700, 1000), "F2": (900, 1100)},
}
F0_RANGE = {"child": (330, 480), "female": (200, 270), "male": (95, 150)}
TRACT = {"child": (0.80, 0.95), "female": (0.92, 1.05), "male": (1.0, 1.18)}  # alpha (WORLD warp)
FS_SCALE = {"child": (1.12, 1.32), "female": (0.98, 1.12), "male": (0.86, 1.0)}  # formant scale in FS
VTYPE_P = {"child": 0.3, "female": 0.27, "male": 0.43}
STYLES = ["normal", "normal", "normal", "breathy", "shout", "loud"]

# Held-out voices (whole voices never in train). Voice ids: see work/src/index.json
TEST_TTS_VOICES = {"espeak-ja-f5", "espeak-ja-m7", "espeak-ja-klatt6", "espeak-ja-whisper",
                   "mb-jp3", "piper-hifi-spk1"}
N_FS_VOICES = 60
TEST_FS_VOICE_IDX = {i for i in range(N_FS_VOICES) if i % 6 == 0}  # 10 of 60

LICENCE_OF_ENGINE = {
    "espeak-ng": "ESPEAK-NG-GPL3",
    "mbrola": "MBROLA-JP-RESTRICTED",
    "piper:hi_fi_captain": "PIPER-HIFI-CAPTAIN-CC-BY-NC-SA-4.0",
    "piper:kokoro": "PIPER-KOKORO-CC0",
    "pyopenjtalk": "PYOPENJTALK-HTS-UNVERIFIED",
    "synthetic": "SYNTH-OWN-CODE",
}
TOOL_LICENCE = {"world": "WORLD-PYWORLD-UNVERIFIED", "synth": "NUMPY-SCIPY-BSD/OWN-CODE"}


def licence_for(src_engine, voice_id):
    if src_engine == "espeak-ng":
        return LICENCE_OF_ENGINE["espeak-ng"]
    if src_engine == "mbrola":
        return LICENCE_OF_ENGINE["mbrola"]
    if src_engine == "piper":
        return LICENCE_OF_ENGINE["piper:hi_fi_captain"] if "hifi" in voice_id else LICENCE_OF_ENGINE["piper:kokoro"]
    if src_engine == "pyopenjtalk":
        return LICENCE_OF_ENGINE["pyopenjtalk"]
    return LICENCE_OF_ENGINE["synthetic"]


def U(r, lo_hi):
    return r.uniform(lo_hi[0], lo_hi[1])


# ----------------------------------------------------------------------------- augmentation
def aug_reverb(r, x):
    rt60 = U(r, (0.15, 1.0))
    n = int(rt60 * FS)
    t = np.arange(n) / FS
    ir = np.random.RandomState(r.randint(0, 2**31 - 1)).randn(n) * np.exp(-6.9 * t / rt60)
    ir[0] = 1.0
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-9
    y = fftconvolve(x, ir)[: len(x)]
    wet = U(r, (0.1, 0.4))
    y = (1 - wet) * x + wet * y * (np.sqrt(np.sum(x ** 2)) / (np.sqrt(np.sum(y ** 2)) + 1e-9))
    return y, f"reverb{rt60:.2f}s_wet{wet:.2f}"


def aug_noise(r, x):
    kind = r.choice(["white", "pink", "hum"])
    rs = np.random.RandomState(r.randint(0, 2**31 - 1))
    w = rs.randn(len(x))
    if kind == "white":
        nz = w
    elif kind == "pink":
        nz = lfilter([0.049922035, -0.095993537, 0.050612699, -0.004408786],
                     [1, -2.494956002, 2.017265875, -0.522189400], w)
    else:
        t = np.arange(len(x)) / FS
        base = r.choice([50.0, 60.0])
        nz = sum(np.sin(2 * np.pi * base * h * t + rs.uniform(0, 6.28)) / h for h in (1, 2, 3)) + 0.05 * w
    snr = U(r, (10, 35))
    p_sig = np.mean(x ** 2) + 1e-12
    p_nz = np.mean(nz ** 2) + 1e-12
    y = x + nz * np.sqrt(p_sig / p_nz / 10 ** (snr / 10))
    return y, f"noise-{kind}_snr{snr:.0f}"


def aug_phone(r, x):
    lo, hi = r.choice([(300, 3400), (250, 3600), (400, 3000)])
    sos = butter(4, [lo, hi], btype="bandpass", fs=FS, output="sos")
    y = sosfilt(sos, x)
    tag = f"phone{lo}-{hi}"
    if r.random() < 0.6:  # narrowband codec: go down to 8 kHz and back
        from scipy.signal import resample_poly
        y = resample_poly(resample_poly(y, 1, 2), 2, 1)[: len(x)]
        tag += "_8k"
    mu = 255.0
    y = y / (np.max(np.abs(y)) + 1e-9)
    y = np.sign(y) * np.log1p(mu * np.abs(y)) / np.log1p(mu)
    y = np.round(y * 127) / 127  # 8-bit companding
    y = np.sign(y) * (np.expm1(np.abs(y) * np.log1p(mu)) / mu)
    return y, tag


def apply_augs(r, x):
    tags = []
    if r.random() < 0.35:
        x, t = aug_reverb(r, x); tags.append(t)
    if r.random() < 0.30:
        x, t = aug_noise(r, x); tags.append(t)
    if r.random() < 0.20:
        x, t = aug_phone(r, x); tags.append(t)
    return x, tags


def finish(r, x):
    fade = int(0.015 * FS)
    x = x.copy()
    if len(x) > 2 * fade:
        x[:fade] *= np.linspace(0, 1, fade)
        x[-fade:] *= np.linspace(1, 0, fade)
    peak_db = U(r, (-12, -3))
    x = x / (np.max(np.abs(x)) + 1e-9) * 10 ** (peak_db / 20)
    return np.clip(x, -1, 1)


# ----------------------------------------------------------------------------- WORLD path
_world_cache = {}


def world_analyze(path):
    if path in _world_cache:
        return _world_cache[path]
    x, sr = sf.read(path, dtype="float64")
    assert sr == FS
    f0, t = pw.dio(x, FS, f0_floor=60.0, f0_ceil=650.0, frame_period=FP)
    f0 = pw.stonemask(x, f0, t, FS)
    sp = pw.cheaptrick(x, f0, t, FS)
    ap = pw.d4c(x, f0, t, FS)
    voiced = f0 > 0
    if voiced.sum() < 3:
        f0 = np.full_like(f0, 150.0)
    else:
        idx = np.arange(len(f0))
        f0 = np.interp(idx, idx[voiced], f0[voiced])
    _world_cache[path] = (f0, sp, ap)
    return _world_cache[path]


def voice_params(r, vtype, style):
    """Draw one set of voice parameters; shared by all halves of a clip."""
    p = dict(vtype=vtype, style=style)
    p["f0_target"] = U(r, F0_RANGE[vtype])
    p["alpha"] = U(r, TRACT[vtype])  # vocal-tract length factor (formant warp)
    p["shout_f0"] = U(r, (1.08, 1.22))
    p["tilt"] = U(r, (0.1, 0.5))
    p["breath"] = U(r, (0.15, 0.4))
    return p


def world_frames(src_path, p, dur):
    """Return (f0, sp, ap) with voice params p applied and time-stretched to dur seconds."""
    style, alpha = p["style"], p["alpha"]
    f0, sp, ap = world_analyze(src_path)
    f0 = f0.copy(); sp = sp.copy(); ap = ap.copy()
    med = np.median(f0[f0 > 0]) if np.any(f0 > 0) else 150.0
    ratio = np.clip(p["f0_target"] / med, 0.5, 3.0)
    if style == "shout":
        ratio *= p["shout_f0"]
    f0 = f0 * ratio
    # frequency warp of spectral envelope: new(f) = old(alpha * f) -> formants scale by 1/alpha
    F = sp.shape[1]
    k = np.arange(F, dtype=float)
    src_k = np.clip(k * alpha, 0, F - 1)
    i0 = np.floor(src_k).astype(int)
    i1 = np.minimum(i0 + 1, F - 1)
    w = src_k - i0
    sp = sp[:, i0] * (1 - w) + sp[:, i1] * w
    freqs = k * FS / (2.0 * (F - 1))
    if style == "shout":
        sp = sp * ((freqs / 1000.0 + 0.05) ** p["tilt"])[None, :]
    if style == "breathy":
        ap = np.clip(ap + p["breath"] * (1 - ap), 0, 1)
        sp = sp * (0.5 + 0.5 * np.exp(-freqs / 2500.0))[None, :]
    # time stretch to target duration
    n_out = max(8, int(round(dur * 1000 / FP)))
    n_in = len(f0)
    t_in = np.arange(n_in)
    idx = np.linspace(0, n_in - 1, n_out)
    f0 = np.interp(idx, t_in, f0)
    sp = interp1d(t_in, sp, axis=0)(idx)
    ap = interp1d(t_in, ap, axis=0)(idx)
    return f0, sp, ap


def world_synth(f0, sp, ap):
    y = pw.synthesize(f0, sp, np.clip(ap, 0, 1), FS, FP)
    return y


def style_post(r, y, style):
    if style == "shout":
        g = U(r, (2.0, 4.0))
        y = np.tanh(g * y) / np.tanh(g)
    elif style == "loud":
        g = U(r, (1.2, 2.0))
        y = np.tanh(g * y) / np.tanh(g)
    elif style == "breathy":
        noise = np.random.RandomState(r.randint(0, 2**31 - 1)).randn(len(y))
        hp = sosfilt(butter(2, 1200, "highpass", fs=FS, output="sos"), noise)
        env = 0.5 + 0.5 * np.sin(np.linspace(0, math.pi, len(y)))
        y = y + U(r, (0.02, 0.08)) * hp / (np.std(hp) + 1e-9) * np.std(y) * env
    return y


# ----------------------------------------------------------------------------- formant synthesis
def glottal_derivative(phase, oq):
    """Rosenberg-like glottal pulse (phase in [0,1)), returned as its derivative."""
    op = oq * 0.6
    g = np.zeros_like(phase)
    m1 = phase < op
    g[m1] = np.sin(0.5 * np.pi * phase[m1] / op) ** 2
    m2 = (phase >= op) & (phase < oq)
    g[m2] = np.cos(0.5 * np.pi * (phase[m2] - op) / (oq - op))
    return np.diff(g, prepend=0.0)


def resonator(x, F, B):
    rr = math.exp(-math.pi * B / FS)
    c = -rr * rr
    b = 2 * rr * math.cos(2 * math.pi * F / FS)
    a = 1 - b - c
    return lfilter([a], [1, -b, -c], x)


def cascade(x, formants):
    y = x
    for F, B in formants:
        y = resonator(y, F, B)
    return y


def fs_synth(r, label, nvar, style, vtype, voice_rs):
    dur = U(r, (0.2, 1.5))
    N = int(round(dur * FS))
    t = np.arange(N) / FS
    f0_base = U(r, F0_RANGE[vtype])
    vib_rate = U(r, (4.0, 7.0))
    vib_depth = U(r, (0.0, 0.02))
    f0 = f0_base * (1 + U(r, (-0.05, 0.05)) * t / dur + vib_depth * np.sin(2 * np.pi * vib_rate * t))
    if style == "shout":
        f0 = f0 * (1 + U(r, (0.10, 0.22)) * np.minimum(t / 0.25, 1.0))
        oq = U(r, (0.42, 0.55))
        asp = U(r, (0.02, 0.05))
    elif style == "breathy":
        oq = U(r, (0.78, 0.9))
        asp = U(r, (0.10, 0.22))
    else:
        oq = U(r, (0.55, 0.7))
        asp = U(r, (0.01, 0.03))
    phase = np.cumsum(f0 / FS) % 1.0
    src = glottal_derivative(phase, oq)
    src = src / (np.max(np.abs(src)) + 1e-9)
    nrs =np.random.RandomState(r.randint(0, 2**31 - 1)).randn(N)
    asp_sig = sosfilt(butter(2, 700, "highpass", fs=FS, output="sos"), nrs) * asp
    src = src + asp_sig
    fscale = U(r, FS_SCALE[vtype]) * voice_rs["fscale_mult"]
    bw_mult = U(r, (0.8, 1.6)) if style != "breathy" else U(r, (1.4, 2.4))

    def oral_tract(sig, lab):
        F = VOWEL_F[lab]
        form = [(U(r, F["F1"]) * fscale, U(r, (60, 110)) * bw_mult),
                (U(r, F["F2"]) * fscale, U(r, (70, 120)) * bw_mult),
                (U(r, F["F3"]) * fscale, U(r, (110, 180)) * bw_mult),
                (U(r, (3300, 3800)) * fscale, U(r, (150, 250)) * bw_mult)]
        return cascade(sig, form)

    if label in VOWELS:
        y = oral_tract(src, label)
    else:
        nasal_key = "n" if nvar in ("n", "open") else "m"
        NF = NASAL_F[nasal_key]
        murmur_f = U(r, NF["murmur"]) * fscale
        murmur = resonator(src, murmur_f, U(r, (50, 90)))
        murmur = resonator(murmur, murmur_f * 2.6, U(r, (100, 160)))  # 2nd nasal pole
        zero_f = U(r, NF["zero"]) * fscale
        q = zero_f / U(r, (150, 260))
        b_n, a_n = iirnotch(zero_f / (FS / 2), q, fs=FS)
        oral_src = lfilter(b_n, a_n, src)
        vowel_for_n = "o" if nvar == "m" else "a"
        if nvar == "m":
            F = {"F1": (300, 380), "F2": (NF["F2"]), "F3": (2200, 2600)}
        else:
            F = {"F1": (300, 420), "F2": (NF["F2"]), "F3": (2300, 2700)}
        form = [(U(r, F["F1"]) * fscale, U(r, (80, 130)) * bw_mult),
                (U(r, F["F2"]) * fscale, U(r, (100, 150)) * bw_mult),
                (U(r, F["F3"]) * fscale, U(r, (120, 200)) * bw_mult)]
        locus = cascade(oral_src, form)
        if nvar == "open":
            vow = oral_tract(src, vowel_for_n)
            w = 0.1 + 0.8 * np.clip((t - 0.5 * dur) / (0.5 * dur), 0, 1) ** 1.5
            y = (1 - w) * (murmur + 0.3 * locus) + w * (0.7 * murmur + vow)
        else:
            y = murmur + U(r, (0.2, 0.45)) * locus

    y = y * (1 + U(r, (0.0, 0.03)) * np.sin(2 * np.pi * U(r, (3, 9)) * t + U(r, (0, 6.3))))
    y = style_post(r, y, style)
    return y, dict(f0=float(np.median(f0)), fscale=fscale, dur=dur, oq=oq)


def make_fs_voice_bank(seed=7):
    rs = random.Random(seed)
    bank = []
    for i in range(N_FS_VOICES):
        vtype = rs.choices(["child", "female", "male"], weights=[0.3, 0.27, 0.43])[0]
        bank.append(dict(voice_id=f"fs-v{i:02d}", vtype=vtype, fscale_mult=rs.uniform(0.95, 1.05)))
    return bank


# ----------------------------------------------------------------------------- main
def main():
    with open(os.path.join(SRC, "index.json"), encoding="utf-8") as f:
        index = json.load(f)
    rng = random.Random(42)
    np.random.seed(42)
    os.makedirs(OUT, exist_ok=True)
    rows = []
    clip_no = 0

    def write(x, label, nvar, voice_id, group, method, engine, style, vtype, f0, fscale, src_file, extra_tags, dur_s):
        nonlocal clip_no
        clip_no += 1
        cid = f"syn{clip_no:06d}"
        split = "test" if (group in TEST_TTS_VOICES or (group.startswith("fs-v") and int(group[4:]) in TEST_FS_VOICE_IDX)) else "train"
        x, tags = apply_augs(rng_aug, x)
        x = finish(rng_aug, x)
        rel = os.path.join("wav", split, label, cid + ".wav")
        os.makedirs(os.path.dirname(os.path.join(OUT, rel)), exist_ok=True)
        sf.write(os.path.join(OUT, rel), x.astype(np.float32), FS, subtype="PCM_16")
        lic = licence_for(engine, voice_id)
        rows.append(dict(
            path=rel, clip_id=cid, label=label, nasal_variant=nvar, voice_id=voice_id, voice_group=group,
            split=split, method=method, engine=engine, licence_source=lic,
            licence_tool=(TOOL_LICENCE["world"] if method != "formant_synth" else TOOL_LICENCE["synth"]),
            style=style, vtype=vtype, f0_hz=round(float(f0), 1), formant_scale=round(float(fscale), 4),
            dur_s=round(len(x) / FS, 3), augment=";".join(extra_tags + tags) or "none",
            source_file=src_file, seed=clip_no))

    # rng for augmentations, separate stream
    rng_aug = random.Random(4242)

    # -- group sources by label and voice -----------------------------------------
    by_label = {lab: [s for s in index if s["label"] == lab] for lab in LABELS}
    print("sources per label:", {k: len(v) for k, v in by_label.items()})

    # -- 1. direct TTS clips + WORLD-derived clips ------------------------------------
    for lab in LABELS:
        srcs = by_label[lab]
        n_src = len(srcs)
        per_src = max(1, math.ceil(WORLD_PER_LABEL / n_src))
        for s in srcs:
            src_path = os.path.join(SRC, s["src"])
            voice_id = s["voice_id"]
            engine = s["engine"]
            x_direct, sr = sf.read(src_path, dtype="float64")
            x_direct = x_direct / (np.max(np.abs(x_direct)) + 1e-9)
            nvar = "" if lab in VOWELS else s["variant"]
            if lab == "n" and nvar not in ("n", "m"):
                nvar = "n"
            # direct: the raw source as generated (duration as generated)
            fdur = len(x_direct) / FS
            if 0.2 <= fdur <= 1.5:
                write(x_direct, lab, nvar, voice_id, voice_id, "tts_direct", engine, "normal", "", 0.0, 1.0,
                      s["src"], [], fdur)
            for _ in range(per_src):
                vtype = rng.choices(["child", "female", "male"], weights=[VTYPE_P[k] for k in ("child", "female", "male")])[0]
                style = rng.choice(STYLES)
                dur = U(rng, (0.2, 1.5))
                p = voice_params(rng, vtype, style)
                f0, sp, ap = world_frames(src_path, p, dur)
                y = world_synth(f0, sp, ap)
                y = style_post(rng, y, style)
                write(y, lab, nvar, voice_id, voice_id, "world_shift", engine, style, vtype,
                      np.median(f0), p["alpha"], s["src"], [f"world_alpha{p['alpha']:.2f}"], len(y) / FS)

    # -- 2. open-n: nasal source frames followed by a vowel source frames, same voice ---
    n_srcs = [s for s in by_label["n"] if s["variant"] == "n"]
    rng.shuffle(n_srcs)
    made = 0
    attempts = 0
    while made < OPEN_N and attempts < OPEN_N * 20:
        attempts += 1
        ns = rng.choice(n_srcs)
        cands = [s for s in by_label["a"] + by_label["o"] if s["voice_id"] == ns["voice_id"]]
        if not cands:
            continue
        vs = rng.choice(cands)
        vtype = rng.choices(["child", "female", "male"], weights=[VTYPE_P[k] for k in ("child", "female", "male")])[0]
        style = rng.choice(["normal", "normal", "breathy", "loud"])
        dur = U(rng, (0.3, 1.5))
        p = voice_params(rng, vtype, style)  # one voice for both halves
        fn, sn, an = world_frames(os.path.join(SRC, ns["src"]), p, dur * 0.4)
        fv, sv, av = world_frames(os.path.join(SRC, vs["src"]), p, dur * 0.6)
        f0 = np.concatenate([fn, fv]); sp = np.concatenate([sn, sv]); ap = np.concatenate([an, av])
        y = world_synth(f0, sp, ap)
        y = style_post(rng, y, style)
        write(y, "n", "open", ns["voice_id"], ns["voice_id"], "open_n_world", ns["engine"], style, vtype,
              np.median(f0), p["alpha"], ns["src"] + "+" + vs["src"], [f"world_alpha{p['alpha']:.2f}"],
              len(y) / FS)
        made += 1
    print("open-n made:", made)

    # -- 3. pure formant synthesis with random voices ----------------------------------
    bank = make_fs_voice_bank()
    for lab in LABELS:
        for k in range(FS_PER_LABEL):
            v = rng.choice(bank)
            style = rng.choice(STYLES)
            if lab == "n":
                nvar = rng.choice(["n", "m", "open"])
            else:
                nvar = ""
            rs = {"fscale_mult": v["fscale_mult"]}
            r_fs = random.Random(rng.random())
            y, info = fs_synth(r_fs, lab, nvar, style, v["vtype"], rs)
            write(y, lab, nvar, v["voice_id"], v["voice_id"], "formant_synth", "synthetic", style, v["vtype"],
                  info["f0"], info["fscale"], "none", [], info["dur"])

    # -- manifest -------------------------------------------------------------------
    fields = list(rows[0].keys())
    with open(os.path.join(OUT, "manifest.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        w.writerows(rows)
    print("clips:", len(rows))


if __name__ == "__main__":
    main()

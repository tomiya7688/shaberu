# Shared evaluation helpers: clip loading, noise mixing, manifest of TTS and human clips.
import os, glob, json, random
import numpy as np, soundfile as sf
ROOT = "/tmp/claude-0/s/980649075994/scratchpad/words"
SR = 16000
TARGETS = {"small_jump": "ぴょん", "big_jump": "ジャンプ", "crouch": "しゃがむ",
           "turn_around": "くるり", "stop": "とまれ"}
NEAR_KEYS = [f"near{i}" for i in range(10)]
NEAR_TEXT = ["ぴょんぴょん", "じゃんけん", "しゃがみ", "はい", "やめて", "うしろ", "ありがとう", "ちょっと", "おはよう", "ねえ"]

def load(path):
    x, sr = sf.read(path, dtype="float32")
    assert sr == SR and x.ndim == 1
    return x

def pad(x, pre=0.3, post=1.2):
    return np.concatenate([np.zeros(int(pre*SR), np.float32), x, np.zeros(int(post*SR), np.float32)])

def rms(x):
    return float(np.sqrt(np.mean(x**2) + 1e-12))

def pink(n, rng):
    w = rng.standard_normal(n)
    W = np.fft.rfft(w)
    f = np.fft.rfftfreq(n, 1/SR); f[0] = f[1]
    x = np.fft.irfft(W / np.sqrt(f), n)
    return (x / (np.std(x) + 1e-9)).astype(np.float32)

def mix_snr(sig, noise, snr_db):
    # noise is scaled so that rms(sig)/rms(noise) = 10^(snr/20); noise tiled/cut to length
    if len(noise) < len(sig):
        noise = np.tile(noise, int(np.ceil(len(sig)/len(noise))))
    noise = noise[:len(sig)]
    g = rms(sig) / (rms(noise) * 10**(snr_db/20))
    return (sig + g*noise).astype(np.float32)

def onset_sec(x, thr_rel=0.05, frame=0.01):
    n = int(frame*SR)
    m = len(x)//n
    r = np.sqrt(np.mean(x[:m*n].reshape(m, n)**2, axis=1))
    idx = np.where(r > thr_rel * r.max())[0]
    return float(idx[0]*frame) if len(idx) else 0.0

def tts_items():
    items = []
    for d in sorted(glob.glob(f"{ROOT}/data/tts/*/")):
        voice = os.path.basename(d.rstrip("/"))
        for p in sorted(glob.glob(d + "*.wav")):
            key = os.path.basename(p)[:-4]
            if key in TARGETS:
                items.append(dict(id=f"{voice}/{key}", path=p, kind="tts_pos", label=key, voice=voice))
            else:
                items.append(dict(id=f"{voice}/{key}", path=p, kind="tts_neg", label=None, voice=voice, text=key))
    return items

def human_items():
    return json.load(open(f"{ROOT}/data/manifest_human.json", encoding="utf-8"))

def babble_pool():
    return json.load(open(f"{ROOT}/data/babble_pool.json"))

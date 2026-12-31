"""Generate raw held-vowel / nasal source clips from free TTS engines.

Output: /home/user/voice-data/work/src/<voice_id>/<label>_<variant>_<k>.wav  (16 kHz mono float32)
        /home/user/voice-data/work/src/index.json

Run as:  /home/user/voice-data/venv/bin/python -I make_sources.py
"""
import json
import os
import random
import subprocess

import numpy as np
import soundfile as sf
from scipy.signal import resample_poly

WORK = "/home/user/voice-data/work"
SRC = os.path.join(WORK, "src")
TMP = os.path.join(WORK, "tmp_tts")
FS = 16000
LABELS = ["a", "e", "i", "o", "n"]
rng = random.Random(20261225)

# espeak-ng phoneme for each label (held long vowel / nasal)
ESPEAK_PH = {"a": "[[a:]]", "e": "[[e:]]", "i": "[[i:]]", "o": "[[o:]]", "n": "[[n:]]"}
# Piper / pyopenjtalk written text for each label (hiragana held with ー)
TEXT = {"a": "あー", "e": "えー", "i": "いー", "o": "おー", "n": "んー"}

ESPEAK_VARIANTS = ["", "f1", "f2", "f3", "f4", "f5", "m1", "m2", "m3", "m4", "m5", "m6", "m7",
                   "croak", "whisper", "whisperf", "klatt", "klatt2", "klatt3", "klatt4",
                   "klatt5", "klatt6"]
MBROLA_VOICES = ["mb-jp1", "mb-jp2", "mb-jp3"]


def trim_silence(x, sr, thr_db=-38.0, pad=0.02):
    env = np.abs(x)
    win = max(1, int(0.01 * sr))
    env = np.convolve(env, np.ones(win) / win, mode="same")
    peak = env.max() + 1e-9
    idx = np.where(env > peak * 10 ** (thr_db / 20))[0]
    if idx.size == 0:
        return x
    p = int(pad * sr)
    a = max(0, idx[0] - p)
    b = min(len(x), idx[-1] + p)
    return x[a:b]


def to16k(x, sr):
    if sr == FS:
        return x
    from math import gcd
    g = gcd(FS, sr)
    return resample_poly(x, FS // g, sr // g)


def save(path, x):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    x = x.astype(np.float32)
    x = x / (np.abs(x).max() + 1e-9) * 0.5  # peak-normalise sources; dataset stage re-levels
    sf.write(path, x, FS, subtype="PCM_16")


def espeak_source(voice, phon, pitch, speed, out_tmp):
    cmd = ["espeak-ng", "-v", voice, "-p", str(pitch), "-s", str(speed), "-w", out_tmp, phon]
    subprocess.run(cmd, check=True, capture_output=True)
    x, sr = sf.read(out_tmp, dtype="float64")
    return to16k(trim_silence(x, sr), sr)


def main():
    os.makedirs(SRC, exist_ok=True)
    os.makedirs(TMP, exist_ok=True)
    index = []

    # ---- 1. espeak-ng native Japanese + variants, and MBROLA JP voices -------------
    voices = [("espeak-ja" + ("" if v == "" else "-" + v), "ja" + ("" if v == "" else "+" + v), "espeak-ng")
              for v in ESPEAK_VARIANTS]
    voices += [(v, v, "mbrola") for v in MBROLA_VOICES]
    for vid, espec, engine in voices:
        # 'n' (alveolar) and 'm' (bilabial-like nasal) for the nasal class
        jobs = []
        for lab in LABELS:
            jobs.append((lab, "vowel" if lab != "n" else "n", ESPEAK_PH[lab]))
        jobs.append(("n", "m", "[[m:]]"))
        for lab, variant, phon in jobs:
            for k in range(2):
                pitch = rng.randint(20, 80)
                speed = rng.randint(95, 150)
                tmp = os.path.join(TMP, "e.wav")
                try:
                    x = espeak_source(espec, phon, pitch, speed, tmp)
                except subprocess.CalledProcessError:
                    continue
                if len(x) < FS * 0.15:
                    continue
                rel = os.path.join(vid, f"{lab}_{variant}_{k}.wav")
                save(os.path.join(SRC, rel), x)
                index.append(dict(voice_id=vid, engine=engine, label=lab, variant=variant,
                                  src=rel, dur_src=round(len(x) / FS, 3), pitch_arg=pitch, speed_arg=speed))
    print("espeak/mbrola sources:", len(index))

    # ---- 2. Piper Japanese voices (hi_fi_captain speakers 0/1, kokoro) ------------
    from piper import PiperVoice
    from piper.config import SynthesisConfig
    piper_models = [
        ("piper-hifi-spk0", "hi_fi_captain", 0),
        ("piper-hifi-spk1", "hi_fi_captain", 1),
        ("piper-kokoro", "kokoro", 0),
    ]
    for vid, model, spk in piper_models:
        base = f"/home/user/voice-data/tts/piper/{model}.onnx"
        voice = PiperVoice.load(base, config_path=base + ".json")
        for lab in LABELS:
            variant = "n" if lab == "n" else "vowel"
            for k in range(3):
                cfg = SynthesisConfig(speaker_id=spk, length_scale=round(rng.uniform(1.0, 1.7), 2),
                                      noise_scale=round(rng.uniform(0.35, 0.8), 2),
                                      noise_w_scale=round(rng.uniform(0.2, 0.6), 2))
                chunks = list(voice.synthesize(TEXT[lab], syn_config=cfg))
                x = np.concatenate([np.frombuffer(c.audio_int16_bytes, dtype=np.int16) for c in chunks])
                x = x.astype(np.float64) / 32768.0
                x = to16k(trim_silence(x, 22050), 22050)
                rel = os.path.join(vid, f"{lab}_{variant}_{k}.wav")
                save(os.path.join(SRC, rel), x)
                index.append(dict(voice_id=vid, engine="piper", label=lab, variant=variant,
                                  src=rel, dur_src=round(len(x) / FS, 3), length_scale=cfg.length_scale))
        # m-like nasal from the same piper voice: lowered later in dataset stage (WORLD warp)
    print("after piper:", len(index))

    # ---- 3. pyopenjtalk (bundled HTS Japanese voice) ------------------------------
    import pyopenjtalk
    vid = "pyopenjtalk-hts"
    for lab in LABELS:
        variant = "n" if lab == "n" else "vowel"
        for k in range(3):
            speed = round(rng.uniform(0.7, 1.25), 2)
            x, sr = pyopenjtalk.tts(TEXT[lab], speed=speed)
            x = x.astype(np.float64)
            x = x / (np.abs(x).max() + 1e-9)
            x = to16k(trim_silence(x, sr), sr)
            rel = os.path.join(vid, f"{lab}_{variant}_{k}.wav")
            save(os.path.join(SRC, rel), x)
            index.append(dict(voice_id=vid, engine="pyopenjtalk", label=lab, variant=variant,
                              src=rel, dur_src=round(len(x) / FS, 3), speed=speed))
    print("total sources:", len(index))

    with open(os.path.join(SRC, "index.json"), "w", encoding="utf-8") as f:
        json.dump(index, f, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()

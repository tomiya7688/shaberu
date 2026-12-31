# Generate TTS test utterances (Piper ja voices + espeak-ng ja). TTS, not human speech.
import os, subprocess, wave, sys
from piper import PiperVoice, SynthesisConfig
ROOT = "/tmp/claude-0/s/980649075994/scratchpad/words"
OUT = os.path.join(ROOT, "data/tts")
DL = os.path.join(ROOT, "dl_tts")
WORDS = {"small_jump": "ぴょん", "big_jump": "ジャンプ", "crouch": "しゃがむ",
         "turn_around": "くるり", "stop": "とまれ"}
NEAR = ["ぴょんぴょん", "じゃんけん", "しゃがみ", "はい", "やめて", "うしろ", "ありがとう", "ちょっと", "おはよう", "ねえ"]
SPEEDS = {"s08": 0.8, "s10": 1.0, "s125": 1.25}  # piper length_scale (>1 = slower)
PIPER = {"piper_hifi_spk0": ("hi_fi_captain", 0), "piper_hifi_spk1": ("hi_fi_captain", 1),
         "piper_kokoro": ("kokoro", None)}

def to16k(src, dst):
    subprocess.run(["sox", src, "-r", "16000", "-c", "1", "-b", "16", dst], check=True)

def main():
    os.makedirs(OUT, exist_ok=True)
    tmp = os.path.join(ROOT, "data/tts_raw"); os.makedirs(tmp, exist_ok=True)
    texts = dict(WORDS); texts.update({f"near{i}": t for i, t in enumerate(NEAR)})
    for vname, (model, sid) in PIPER.items():
        voice = PiperVoice.load(os.path.join(DL, f"ja_JP-{model}-medium.onnx"))
        for sname, ls in SPEEDS.items():
            d = os.path.join(OUT, f"{vname}_{sname}"); os.makedirs(d, exist_ok=True)
            for key, text in texts.items():
                raw = os.path.join(tmp, f"{vname}_{sname}_{key}.wav")
                with wave.open(raw, "wb") as wf:
                    voice.synthesize_wav(text, wf, SynthesisConfig(speaker_id=sid, length_scale=ls))
                to16k(raw, os.path.join(d, f"{key}.wav"))
    # espeak-ng Japanese (formant voice), 3 speeds
    for sname, wpm in {"s08": 110, "s10": 150, "s125": 190}.items():
        d = os.path.join(OUT, f"espeak_ja_{sname}"); os.makedirs(d, exist_ok=True)
        for key, text in texts.items():
            raw = os.path.join(tmp, f"espeak_{sname}_{key}.wav")
            subprocess.run(["espeak-ng", "-v", "ja", "-s", str(wpm), "-w", raw, text], check=True)
            to16k(raw, os.path.join(d, f"{key}.wav"))
    print("done")

if __name__ == "__main__":
    main()

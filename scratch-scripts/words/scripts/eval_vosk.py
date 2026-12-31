# Vosk small-ja, grammar-restricted (5 command words + [unk]); streaming simulation in 100 ms chunks.
import sys, os, json, time, random
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
from evalcore import *
from vosk import Model, KaldiRecognizer, SetLogLevel
SetLogLevel(-1)
MODE = sys.argv[1] if len(sys.argv) > 1 else "grammar"   # grammar | open
MODEL_DIR = f"{ROOT}/models/vosk-model-small-ja-0.22"
CHUNK = int(0.1*SR)
model = Model(MODEL_DIR)
GRAMMAR = json.dumps(list(TARGETS.values()) + ["[unk]"], ensure_ascii=False)
rng = np.random.default_rng(7)
babble_paths = babble_pool()
TGT_TEXT = {v: k for k, v in TARGETS.items()}

def run_stream(x):
    """Return (first_trigger_label, trigger_time_sec, n_audio_sec, wall_sec)."""
    rec = KaldiRecognizer(model, SR, GRAMMAR) if MODE == "grammar" else KaldiRecognizer(model, SR)
    rec.SetWords(False)
    pcm = (np.clip(x, -1, 1) * 32767).astype(np.int16).tobytes()
    step = CHUNK * 2
    t0 = time.perf_counter(); trig = None; trig_t = None; texts = []
    for i in range(0, len(pcm), step):
        end_sample = min(len(pcm)//2, i//2 + CHUNK)
        rec.AcceptWaveform(pcm[i:i+step])
        cand = []
        p = json.loads(rec.PartialResult()).get("partial", "")
        cand.append(p)
        texts.append(p)
        for c in cand:
            s = c.replace(" ", "")
            for lab, word in TARGETS.items():
                if trig is None and word in s:
                    trig, trig_t = lab, end_sample/SR
        if trig is not None:
            break
    if trig is None:
        fin = json.loads(rec.FinalResult()).get("text", "").replace(" ", "")
        for lab, word in TARGETS.items():
            if word in fin:
                trig, trig_t = lab, len(x)/SR
    wall = time.perf_counter() - t0
    return trig, trig_t, len(x)/SR, wall

def conditions_for(x, kind):
    """Yield (condition_name, audio) variants."""
    yield "clean", x
    if kind in ("tts_pos", "tts_neg"):
        yield "pink10", mix_snr(x, pink(len(x), rng), 10)
        yield "pink0", mix_snr(x, pink(len(x), rng), 0)
        b = load(babble_paths[rng.integers(len(babble_paths))])
        yield "babble5", mix_snr(x, np.concatenate([load(babble_paths[j]) for j in rng.integers(len(babble_paths), size=3)]), 5)
    else:
        yield "pink10", mix_snr(x, pink(len(x), rng), 10)

def main():
    res = []
    tts = tts_items(); hum = human_items()
    t_all = time.perf_counter()
    for it in tts:
        x = pad(load(it["path"]))
        on = onset_sec(load(it["path"])) + 0.3  # pad offset
        for cond, xa in conditions_for(x, it["kind"]):
            trig, tt, dur, wall = run_stream(xa)
            res.append(dict(id=it["id"], kind=it["kind"], label=it["label"], voice=it["voice"], cond=cond,
                            pred=trig, trig_t=tt, onset=on, dur=dur, wall=wall))
    for it in hum:
        x = pad(load(it["path"]), 0.0, 0.3)
        for cond, xa in conditions_for(x, it["kind"]):
            trig, tt, dur, wall = run_stream(xa)
            res.append(dict(id=it["id"], kind=it["kind"], label=it.get("label"), voice="human", cond=cond,
                            pred=trig, trig_t=tt, onset=None, dur=dur, wall=wall, sentence=it.get("sentence")))
    out = f"{ROOT}/results/vosk_{MODE}.json"
    os.makedirs(os.path.dirname(out), exist_ok=True)
    json.dump(res, open(out, "w"), ensure_ascii=False)
    print("wrote", out, len(res), "evals in", round(time.perf_counter()-t_all, 1), "s")

if __name__ == "__main__":
    main()

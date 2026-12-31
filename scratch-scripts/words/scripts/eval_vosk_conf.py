# Vosk grammar mode with word confidence from endpointed results (SetWords). Stores all
# (label, confidence, endpoint-time) events per clip so thresholds can be swept offline.
import sys, os, json, time
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
from evalcore import *
from vosk import Model, KaldiRecognizer, SetLogLevel
SetLogLevel(-1)
model = Model(f"{ROOT}/models/vosk-model-small-ja-0.22")
GRAMMAR = json.dumps(list(TARGETS.values()) + ["[unk]"], ensure_ascii=False)
W2L = {v: k for k, v in TARGETS.items()}
CHUNK = int(0.1*SR)
rng = np.random.default_rng(7)  # same noise draws as eval_vosk.py (same call order)
babble_paths = babble_pool()

def run_events(x):
    rec = KaldiRecognizer(model, SR, GRAMMAR); rec.SetWords(True)
    pcm = (np.clip(x, -1, 1) * 32767).astype(np.int16).tobytes()
    ev = []; t0 = time.perf_counter(); n = len(pcm)//2
    def harvest(js, t):
        for w in js.get("result", []):
            if w["word"] in W2L:
                ev.append([W2L[w["word"]], float(w["conf"]), t, float(w["start"]), float(w["end"])])
    for i in range(0, len(pcm), CHUNK*2):
        t = min(n, i//2 + CHUNK)/SR
        if rec.AcceptWaveform(pcm[i:i+CHUNK*2]):
            harvest(json.loads(rec.Result()), t)
    harvest(json.loads(rec.FinalResult()), len(x)/SR)
    return ev, len(x)/SR, time.perf_counter()-t0


def conditions_for(x, kind):
    yield "clean", x
    if kind in ("tts_pos", "tts_neg"):
        yield "pink10", mix_snr(x, pink(len(x), rng), 10)
        yield "pink0", mix_snr(x, pink(len(x), rng), 0)
        yield "babble5", mix_snr(x, np.concatenate([load(babble_paths[j]) for j in rng.integers(len(babble_paths), size=3)]), 5)
    else:
        yield "pink10", mix_snr(x, pink(len(x), rng), 10)

def main():
    res = []
    for it in tts_items():
        x = pad(load(it["path"])); on = onset_sec(load(it["path"])) + 0.3
        for cond, xa in conditions_for(x, it["kind"]):
            ev, dur, wall = run_events(xa)
            res.append(dict(id=it["id"], kind=it["kind"], label=it["label"], voice=it["voice"], cond=cond, onset=on, dur=dur, wall=wall, events=ev))
    for it in human_items():
        x = pad(load(it["path"]), 0.0, 0.3)
        for cond, xa in conditions_for(x, it["kind"]):
            ev, dur, wall = run_events(xa)
            res.append(dict(id=it["id"], kind=it["kind"], label=it.get("label"), voice="human", cond=cond, onset=None, dur=dur, wall=wall, events=ev, sentence=it.get("sentence")))
    out = f"{ROOT}/results/vosk_conf_events.json"
    json.dump(res, open(out, "w"), ensure_ascii=False)
    print("wrote", out, len(res))

if __name__ == "__main__":
    main()

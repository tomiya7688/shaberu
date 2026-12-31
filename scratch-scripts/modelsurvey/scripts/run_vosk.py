#!/usr/bin/env python3
"""Stream every clip through Vosk small-ja in 100 ms chunks (live-like), record:
  pred      : mapped label of the final result after the whole 3 s clip
  lat       : audio time (from speech onset) at which a partial/final result first mapped to the
              correct label, for clips predicted correctly
  cpu       : process CPU seconds for the decode of the clip
Run with the venv python in -I mode.
"""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import common  # noqa: E402
import numpy as np  # noqa: E402
import vosk  # noqa: E402

MODEL = os.path.join(common.ROOT, "downloads", "vosk", "vosk-model-small-ja-0.22")
CHUNK = 1600  # 100 ms at 16 kHz


def lab(txt):
    """[unk] is the grammar's reject: it means 'no sound', i.e. empty."""
    if txt.strip() == "[unk]":
        return ""
    return common.to_label(txt)


def main():
    # mode "free": open dictation. mode "grammar": closed phrase list of the 8 sounds plus [unk].
    mode = sys.argv[1] if len(sys.argv) > 1 else "free"
    grammar = json.dumps(["あ", "い", "う", "え", "お", "ん", "し", "や", "[unk]"], ensure_ascii=False)
    vosk.SetLogLevel(-1)
    model = vosk.Model(MODEL)
    rows = common.load_manifest()
    out = []
    for r in rows:
        if not r["file"]:
            continue
        audio = common.read_wav16(os.path.join(common.CLIPS16, r["file"]))
        pcm = (np.clip(audio, -1, 1) * 32767).astype(np.int16).tobytes()
        onset = float(r["onset_s"])
        exp = r["expected_sound"]
        rec = vosk.KaldiRecognizer(model, 16000, grammar) if mode == "grammar" else vosk.KaldiRecognizer(model, 16000)
        first_hit = None
        texts = []
        t0 = time.process_time()
        for i in range(0, len(pcm), CHUNK * 2):
            chunk = pcm[i:i + CHUNK * 2]
            t_end = min(len(pcm), i + CHUNK * 2) / 2 / 16000.0
            if rec.AcceptWaveform(chunk):
                txt = json.loads(rec.Result()).get("text", "")
            else:
                txt = json.loads(rec.PartialResult()).get("partial", "")
            if txt:
                texts.append((round(t_end, 2), txt))
            if first_hit is None and exp and lab(txt) == exp:
                first_hit = t_end
        final = json.loads(rec.FinalResult()).get("text", "")
        cpu = time.process_time() - t0
        # decision: the final result if it is non-empty, else the last non-empty partial
        decide = final
        if not final.strip():
            nonempty = [t for _, t in texts if t.strip() and t.strip() != "[unk]"]
            decide = nonempty[-1] if nonempty else ""
        pred = lab(decide)
        lat = None
        if exp and pred == exp and first_hit is not None:
            lat = round(first_hit - onset, 3)
        out.append({"file": r["file"], "voice": r["voice"], "kana": r["kana"], "held": r["held"],
                    "dur": r["dur"], "level": r["level"], "noise": r["noise"],
                    "expected": exp, "text": final, "pred": pred, "lat": lat,
                    "cpu": round(cpu, 4), "decided_from": decide, "partials": texts})
    res_path = os.path.join(common.ROOT, "results", "vosk_small_ja_%s.json" % mode)
    with open(res_path, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    s = common.score(out)
    print("vosk small-ja, mode=%s" % mode)
    print(common.fmt_summary(s))
    lats = sorted(x["lat"] for x in out if x["lat"] is not None and x["expected"] in common.CONTROLS)
    cpus = sorted(x["cpu"] for x in out)
    if lats:
        print("  latency (control sounds, correct): n=%d median=%.2fs p90=%.2fs min=%.2fs" % (
            len(lats), lats[len(lats) // 2], lats[int(len(lats) * 0.9)], lats[0]))
    print("  cpu per 3 s clip: median=%.3fs max=%.3fs" % (cpus[len(cpus) // 2], cpus[-1]))


if __name__ == "__main__":
    main()

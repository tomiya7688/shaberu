#!/usr/bin/env python3
"""Re-score every saved result file with the current mapping rules (so all models are scored alike).
Prints per-sound accuracy, control-only accuracy, false positives on non-speech, and per-voice
breakdown for TTS voices. Usage: score_all.py [result.json ...]"""
import glob
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import common  # noqa: E402

CONTROLS = common.CONTROLS


def rescore(recs):
    out = []
    for x in recs:
        d = dict(x)
        txt = x.get("text", "")
        if "decided_from" in x:  # Vosk: decision rule already applied at decode time
            txt = x.get("decided_from", "")
        if txt.strip() == "[unk]":
            d["pred"] = ""
        else:
            d["pred"] = common.to_label(txt)
        out.append(d)
    return out


def control_acc(s):
    hit = n = 0
    for snd in CONTROLS:
        hit += s["per_sound"][snd]["hit"]
        n += s["per_sound"][snd]["n"]
    return hit, n


def main():
    files = sys.argv[1:] or sorted(glob.glob(os.path.join(common.ROOT, "results", "*.json")))
    for f in files:
        recs = json.load(open(f, encoding="utf-8"))
        recs = rescore(recs)
        s = common.score(recs)
        h, n = control_acc(s)
        print("== %s (%d clips)" % (os.path.basename(f), len(recs)))
        print(common.fmt_summary(s))
        print("  CONTROLS a,n,o,e,ya: %d/%d = %.1f%%" % (h, n, 100.0 * h / max(1, n)))
        cpus = sorted(x["cpu"] for x in recs if "cpu" in x)
        if cpus:
            print("  CPU per clip: median %.3fs, max %.3fs" % (cpus[len(cpus) // 2], cpus[-1]))
        # per TTS voice, controls only
        voices = sorted(set(x["voice"] for x in recs if x["voice"] != "none"))
        line = []
        for v in voices:
            sub = [x for x in recs if x["voice"] == v and x["expected"] in CONTROLS]
            ok = sum(1 for x in sub if x["pred"] == x["expected"])
            line.append("%s %d/%d" % (v, ok, len(sub)))
        print("  per voice (controls): " + "; ".join(line))


if __name__ == "__main__":
    main()

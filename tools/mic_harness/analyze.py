#!/usr/bin/env python3
"""Score a mic_harness run: confusion table, latency and false triggers.

Usage: analyze.py MANIFEST EVENTS.tsv [--json OUT.json]

Each speech clip is scored on its FIRST sound press inside the clip window (the clip's start until the
next clip starts). A clip is correct when that press has the expected label AND the command names
pressed in the window equal the expected commands. Non-speech clips (silence, room noise, hiss) count
any sound press or command press as a false trigger.

Latency = press time - (clip start + onset). Includes paplay start-up and the audio path. For "い" the
press is deliberately late (VoiceInput holds a lone い for the ya window), so its latency is reported
separately and is not a defect.
"""
import collections
import csv
import json
import sys


def read_manifest(path):
    with open(path, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f, delimiter="\t"))


def read_events(path):
    clips, sounds, commands, info, frames = [], [], [], {}, None
    with open(path, encoding="utf-8") as f:
        next(f)
        for line in f:
            kind, a, b, t = line.rstrip("\n").split("\t")
            t = float(t)
            if kind == "clip":
                clips.append({"file": a, "onset_ms": float(b), "start_ms": t})
            elif kind == "sound":
                sounds.append((t, a, b == "1"))
            elif kind == "command":
                commands.append((t, a, b == "1"))
            elif kind == "info":
                info[a] = b
            elif kind == "frames":
                frames = (int(a), int(b))
    return clips, sounds, commands, info, frames


def expected_commands(spec):
    return sorted(x.split(":")[0] for x in spec.split(",") if x) if spec else []


def pct(values, p):
    if not values:
        return float("nan")
    v = sorted(values)
    k = min(len(v) - 1, max(0, int(round(p / 100.0 * (len(v) - 1)))))
    return v[k]


def main(argv):
    if len(argv) < 3:
        print(__doc__)
        return 2
    manifest_path, events_path = argv[1], argv[2]
    json_out = argv[argv.index("--json") + 1] if "--json" in argv else None
    manifest = read_manifest(manifest_path)
    clips, sounds, commands, info, frames = read_events(events_path)
    if len(clips) != len(manifest):
        print("warning: %d clips played but %d in manifest" % (len(clips), len(manifest)))

    labels = ["a", "i", "u", "e", "o", "ya", "n", "shi"]
    confusion = collections.defaultdict(collections.Counter)  # expected -> detected (first press)
    per_clip = []
    by_cond = collections.defaultdict(lambda: [0, 0])  # key -> [correct, total]
    lat = collections.defaultdict(list)
    hold_ms = collections.defaultdict(list)
    false_trig = []
    cmd_ok = 0
    cmd_total = 0

    for row, clip in zip(manifest, clips):
        start = clip["start_ms"]
        end = start + float(row["duration_s"]) * 1000.0 + 1200.0
        win_sounds = [s for s in sounds if start <= s[0] < end]
        win_cmds = [c for c in commands if start <= c[0] < end]
        presses = [s for s in win_sounds if s[2]]
        pressed_cmds = sorted({c[1] for c in win_cmds if c[2]})
        exp_sound = row["expected_sound"]
        exp_cmds = expected_commands(row["expected_commands"])

        if not exp_sound:  # non-speech clip
            if presses or pressed_cmds:
                false_trig.append((row["file"], [p[1] for p in presses], pressed_cmds))
            continue

        detected = presses[0][1] if presses else "(none)"
        onset = clip["start_ms"] + clip["onset_ms"]
        ok_sound = detected == exp_sound
        ok_cmd = pressed_cmds == exp_cmds
        cmd_total += 1
        cmd_ok += ok_cmd
        confusion[exp_sound][detected] += 1
        if ok_sound and presses:
            lat[exp_sound].append(presses[0][0] - onset)
        if row["held"] == "1" and presses:
            rel = [s for s in win_sounds if not s[2] and s[1] == presses[0][1] and s[0] > presses[0][0]]
            if rel:
                hold_ms[exp_sound].append(rel[0][0] - presses[0][0])
        for key in ("voice:" + row["voice"], "level:" + row["level"], "noise:" + row["noise"],
                    "held" if row["held"] == "1" else "tap"):
            by_cond[key][0] += int(ok_sound and ok_cmd)
            by_cond[key][1] += 1
        per_clip.append({"file": row["file"], "expected": exp_sound, "detected": detected,
                         "ok_sound": ok_sound, "expected_cmds": exp_cmds, "pressed_cmds": pressed_cmds})

    lines = []
    lines.append("Input: %s clips, capture rate %s Hz, mix rate %s, mic_available=%s" % (
        len(clips), info.get("capture_rate", "?"), info.get("mix_rate", "?"), info.get("mic_available", "?")))
    if frames:
        lines.append("Frames: VoiceInput processed %d of %d expected 30 ms frames (%.1f%%)" % (
            frames[0], frames[1], 100.0 * frames[0] / max(1, frames[1])))
    lines.append("")
    lines.append("## Confusion (speech clips; rows = clip sound, columns = first sound pressed in clip)")
    cols = labels + ["(none)"]
    extra = sorted({d for r in confusion.values() for d in r} - set(cols))
    cols += extra
    lines.append("| expected | n | " + " | ".join(cols) + " | acc |")
    lines.append("|---|---|" + "---|" * len(cols) + "---|")
    tot_ok = tot = 0
    for exp in labels:
        if exp not in confusion:
            continue
        r = confusion[exp]
        n = sum(r.values())
        ok = r.get(exp, 0)
        tot_ok += ok
        tot += n
        cells = [str(r.get(c, 0)) if r.get(c, 0) else "." for c in cols]
        lines.append("| %s | %d | %s | %.0f%% |" % (exp, n, " | ".join(cells), 100.0 * ok / max(1, n)))
    lines.append("")
    lines.append("Sound accuracy (first press = expected): %d/%d = %.1f%%" % (tot_ok, tot, 100.0 * tot_ok / max(1, tot)))
    lines.append("Command accuracy (pressed command names = expected): %d/%d = %.1f%%" % (
        cmd_ok, cmd_total, 100.0 * cmd_ok / max(1, cmd_total)))
    lines.append("")
    lines.append("## Latency from onset to first press (ms; correct detections only)")
    lines.append("| expected | n | p50 | p90 | max |")
    lines.append("|---|---|---|---|---|")
    for exp in labels:
        v = lat.get(exp, [])
        if v:
            lines.append("| %s | %d | %.0f | %.0f | %.0f |" % (exp, len(v), pct(v, 50), pct(v, 90), max(v)))
    lines.append("")
    lines.append("## Held sounds: press to release (ms, p50)")
    for exp, v in sorted(hold_ms.items()):
        lines.append("- %s: n=%d p50=%.0f" % (exp, len(v), pct(v, 50)))
    lines.append("")
    lines.append("## Accuracy by condition (sound and commands both correct)")
    for key in sorted(by_cond):
        ok, n = by_cond[key]
        lines.append("- %s: %d/%d = %.1f%%" % (key, ok, n, 100.0 * ok / max(1, n)))
    lines.append("")
    misses = [p for p in per_clip if not p["ok_sound"] or p["pressed_cmds"] != p["expected_cmds"]]
    lines.append("## Misses (%d of %d speech clips)" % (len(misses), len(per_clip)))
    for p in misses:
        lines.append("- %s: expected %s %s, got %s %s" % (p["file"], p["expected"], p["expected_cmds"],
                                                         p["detected"], p["pressed_cmds"]))
    lines.append("")
    lines.append("## False triggers on non-speech clips: %d" % len(false_trig))
    for f in false_trig:
        lines.append("- %s: sounds %s commands %s" % f)
    report = "\n".join(lines)
    print(report)
    if json_out:
        with open(json_out, "w", encoding="utf-8") as f:
            json.dump({"per_clip": per_clip, "false_triggers": false_trig}, f, ensure_ascii=False, indent=1)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

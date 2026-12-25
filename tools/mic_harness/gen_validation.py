#!/usr/bin/env python3
"""Validation corpus for tuning the recogniser: the calibration voice (ojt_m) with settings that the test set does
not use (other pitch offsets and speeds, a 20 dB room). Used to choose parameters BEFORE the test set is scored.

Usage: gen_validation.py OUT_DIR

Writes OUT_DIR/manifest.tsv in the same format as gen_clips.py, plus 48 kHz WAVs. Voices: val_hi2 (+2 st),
val_lo2 (-2 st), val_r115 (speed x1.15), val_r085 (speed x0.85). Clips are native or long, clean or 20 dB room.
"""
import csv
import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_clips as g  # noqa: E402

VAL_VOICES = {
    "val_hi2": {"ojt": {"fm": 2.0}},
    "val_lo2": {"ojt": {"fm": -2.0}},
    "val_r115": {"ojt": {"r": 1.15}},
    "val_r085": {"ojt": {"r": 0.85}},
}
COMBOS = [("normal", "clean", None), ("quiet", "room", 20.0)]


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    total = int(g.CLIP_SECONDS * g.RATE)
    rows = []
    with tempfile.TemporaryDirectory() as work:
        for voice_id, voice in VAL_VOICES.items():
            for kana, (text, expected, commands) in g.SOUNDS.items():
                speech = g.trim_leading(g.synth(text, voice, work))
                for dur_id, sp in [("native", speech), ("long", g.stretch(speech, g.LONG_TEMPO, work))]:
                    for level, noise_id, snr in COMBOS:
                        noise = g.room_noise(total, 17) if noise_id == "room" else None
                        samples = g.compose(sp, g.LEVELS[level], noise, snr)
                        fname = "%s__%s__%s__%s__%s.wav" % (voice_id, kana, level, noise_id, dur_id)
                        g.write_wav(os.path.join(out, fname), samples)
                        rows.append({"file": fname, "voice": voice_id, "kana": kana, "expected_sound": expected,
                                     "expected_commands": commands, "level": level, "noise": noise_id,
                                     "held": "0", "dur": dur_id, "onset_s": "%.3f" % g.PAD_LEAD,
                                     "duration_s": "%.3f" % g.CLIP_SECONDS})
        for name, samples in [("silence", [0.0] * total),
                              ("room", g.scale_rms(g.room_noise(total, 19), 0.02)),
                              ("hiss", g.scale_rms(g.hiss_noise(total, 23), 0.05))]:
            fname = "none__%s__none__%s__none.wav" % (name, name)
            g.write_wav(os.path.join(out, fname), samples)
            rows.append({"file": fname, "voice": "none", "kana": name, "expected_sound": "",
                         "expected_commands": "", "level": "none", "noise": name, "held": "0", "dur": "none",
                         "onset_s": "0.000", "duration_s": "%.3f" % g.CLIP_SECONDS})
    with open(os.path.join(out, "manifest.tsv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()), delimiter="\t")
        w.writeheader()
        w.writerows(rows)
    print("wrote %d validation clips to %s" % (len(rows), out))
    return 0


if __name__ == "__main__":
    sys.exit(main())

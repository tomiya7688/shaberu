#!/usr/bin/env python3
"""Calibration corpus for the per-player recogniser: one long WAV that plays like a calibration session.

Usage: gen_calibration.py OUT_WAV [--voice=ojt_m]

The WAV is [room-noise lead-in][あ x3][い x3][う x3][え x3][お x3][ん x3][し x3][lead-out], where each
utterance is a separate TTS clip from gen_clips.py (same voice, same synthesis settings) and the room noise
is a low hiss at about the level of a quiet room. The three takes of each sound are different:
  1. native length, clean          2. lengthened (tempo 0.4), clean          3. native length, quiet, 25 dB SNR room noise
The calibration voice is ojt_m. Test clips of other speeds and pitches are NOT used here (see run_mic_harness.sh
--voices=ojt_hi,ojt_lo,ojt_slow,ojt_fast), so calibration and test audio never overlap.

Writes 48 kHz mono 16-bit WAV. Needs the same tools as gen_clips.py.
"""
import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_clips as g  # noqa: E402

SOUND_ORDER = ["a", "i", "u", "e", "o", "n", "shi"]
GAP_S = 0.9
LEAD_S = 1.6
TAIL_S = 1.0
ROOM_RMS = 0.002  # the calibration room's noise floor (quiet room)
LEVEL_SPEECH = 0.1  # normal level (see gen_clips.LEVELS)
QUIET_SPEECH = 0.025


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    out = sys.argv[1]
    voice = g.VOICES["ojt_m"]
    text_of = {k: v[0] for k, v in g.SOUNDS.items()}
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)

    lead_n = int(LEAD_S * g.RATE)
    gap_n = int(GAP_S * g.RATE)

    def hiss(n: int, seed: int) -> list:
        return g.scale_rms(g.room_noise(n, seed), ROOM_RMS)

    speech = {}
    with tempfile.TemporaryDirectory() as work:
        for kid in SOUND_ORDER:
            base = g.trim_leading(g.synth(text_of[kid], voice, work))
            long_ = g.stretch(base, g.LONG_TEMPO, work)
            speech[kid] = [
                g.scale_rms(base, LEVEL_SPEECH),
                g.scale_rms(long_, LEVEL_SPEECH),
                g.scale_rms(base, QUIET_SPEECH),
            ]

    takes = []
    for kid in SOUND_ORDER:
        for k, sp in enumerate(speech[kid]):
            takes.append((kid, k, sp))

    # Build the timeline: lead-in, then per take: speech + gap.
    timeline = list(hiss(lead_n, 41))
    seed = 100
    for kid, k, sp in takes:
        if k == 2:
            # quiet take with room noise at 25 dB SNR over the speech only
            noise = g.room_noise(len(sp) + gap_n, seed)
            nz = g.scale_rms(noise, QUIET_SPEECH * (10 ** (-25.0 / 20.0)))
            clip = [sp[i] + (nz[i] if i < len(nz) else 0.0) for i in range(len(sp))]
            clip += nz[len(sp):len(sp) + gap_n]
        else:
            clip = list(sp) + hiss(gap_n, seed)
        timeline += clip
        seed += 1
    timeline += hiss(int(TAIL_S * g.RATE), 43)

    g.write_wav(out, timeline)
    print("wrote %s: %.1f s, %d takes (%s)" % (out, len(timeline) / g.RATE, len(takes),
                                             " ".join(SOUND_ORDER)))
    return 0


if __name__ == "__main__":
    sys.exit(main())

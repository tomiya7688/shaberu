#!/usr/bin/env python3
"""Generate the microphone test corpus: TTS clips of the game's sounds, plus silence and noise.

Usage: gen_clips.py OUT_DIR

Writes one 16-bit mono 48 kHz WAV per clip and OUT_DIR/manifest.tsv describing it. Every clip is
  [PAD_LEAD s silence][speech, trimmed to start at its first sample][silence up to CLIP_SECONDS]
so the speech onset is at PAD_LEAD in every clip. Speech comes from open-jtalk (male HTS voice,
shifted and slowed by its own options) and espeak-ng (a different, formant synthesiser).

IMPORTANT: these are text-to-speech voices, not human voices. They say the sounds cleanly and
consistently, so results here are an optimistic bound on real microphone use, not a substitute
for testing with people.

Needs: open_jtalk (open-jtalk, open-jtalk-mecab-naist-jdic, hts-voice-nitech-jp-atr503-m001),
espeak-ng and sox (for resampling). Standard library only otherwise.
"""
import csv
import os
import random
import struct
import subprocess
import sys
import tempfile
import wave

RATE = 48000
PAD_LEAD = 0.5
CLIP_SECONDS = 3.0
OJT_DIC = "/var/lib/mecab/dic/open-jtalk/naist-jdic"
OJT_VOICE = "/usr/share/hts-voice/nitech-jp-atr503-m001/nitech_jp_atr503_m001.htsvoice"

# kana id -> (text for TTS, expected sound label, expected commands as "name:pulse|hold")
SOUNDS = {
    "a": ("あ", "a", "jump:pulse"),
    "n": ("ん", "n", "big_jump:pulse"),
    "o": ("お", "o", "crouch:hold"),
    "ya": ("や", "ya", "turn:pulse"),
    "e": ("え", "e", "stop:hold"),
    "i": ("い", "i", ""),
    "u": ("う", "u", ""),
    "shi": ("し", "shi", ""),
}
# Held vowels: longer TTS (a lengthened vowel), used for お and え.
HELD = {
    "o_held": ("おーーー", "o", "crouch:hold"),
    "e_held": ("えーーー", "e", "stop:hold"),
}

# voice id -> function(text) -> path of a 48 kHz mono wav
VOICES = {
    "ojt_m": {"ojt": {}},
    "ojt_hi": {"ojt": {"fm": 5.0}},        # +5 semitones
    "ojt_lo": {"ojt": {"fm": -4.0}},       # -4 semitones
    "ojt_slow": {"ojt": {"r": 0.7}},       # slower speech
    "ojt_fast": {"ojt": {"r": 1.35}},      # faster speech
    "espeak": {"espeak": {"p": 50, "s": 150}},
    "espeak_hi": {"espeak": {"p": 85, "s": 110}},
}


def synth(text: str, voice: dict, workdir: str) -> list:
    raw = os.path.join(workdir, "raw.wav")
    if "ojt" in voice:
        opts = voice["ojt"]
        cmd = ["open_jtalk", "-x", OJT_DIC, "-m", OJT_VOICE, "-ow", raw]
        if "fm" in opts:
            cmd += ["-fm", str(opts["fm"])]
        if "r" in opts:
            cmd += ["-r", str(opts["r"])]
        subprocess.run(cmd, input=text.encode("utf-8"), check=True, capture_output=True)
    else:
        opts = voice["espeak"]
        subprocess.run(["espeak-ng", "-v", "ja", "-p", str(opts["p"]), "-s", str(opts["s"]),
                        "-w", raw, text], check=True, capture_output=True)
    resampled = os.path.join(workdir, "rs.wav")
    subprocess.run(["sox", raw, "-r", str(RATE), "-c", "1", "-b", "16", resampled],
                   check=True, capture_output=True)
    return read_wav(resampled)


def stretch(samples: list, tempo: float, workdir: str) -> list:
    """Pitch-preserving time stretch with sox."""
    src = os.path.join(workdir, "st_in.wav")
    dst = os.path.join(workdir, "st_out.wav")
    write_wav(src, samples)
    subprocess.run(["sox", src, dst, "tempo", "-s", str(tempo)], check=True, capture_output=True)
    return read_wav(dst)


def read_wav(path: str) -> list:
    with wave.open(path, "rb") as w:
        assert w.getnchannels() == 1 and w.getsampwidth() == 2
        assert w.getframerate() == RATE, w.getframerate()
        data = w.readframes(w.getnframes())
    return [s / 32768.0 for s in struct.unpack("<%dh" % (len(data) // 2), data)]


def write_wav(path: str, samples: list) -> None:
    frames = bytearray()
    for s in samples:
        v = int(round(max(-1.0, min(1.0, s)) * 32767))
        frames += struct.pack("<h", v)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(bytes(frames))


def rms(x: list) -> float:
    return (sum(v * v for v in x) / max(1, len(x))) ** 0.5


def trim_leading(x: list, thresh: float = 0.02) -> list:
    """Drop the silence before the first sample above thresh * peak; trailing silence is kept."""
    peak = max((abs(v) for v in x), default=0.0)
    if peak == 0.0:
        return []
    for i, v in enumerate(x):
        if abs(v) >= thresh * peak:
            return x[max(0, i - 48):]  # keep 1 ms before the onset
    return []


def scale_rms(x: list, target: float) -> list:
    cur = rms(x)
    if cur == 0.0:
        return x
    k = target / cur
    return [v * k for v in x]


def room_noise(n: int, seed: int) -> list:
    """Low-passed random walk: room hum/air-conditioning-like, unit RMS before scaling."""
    rng = random.Random(seed)
    y = 0.0
    out = []
    for _ in range(n):
        y = 0.98 * y + rng.uniform(-1.0, 1.0)
        out.append(y)
    return scale_rms(out, 1.0)


def hiss_noise(n: int, seed: int) -> list:
    rng = random.Random(seed)
    return scale_rms([rng.uniform(-1.0, 1.0) for _ in range(n)], 1.0)


def compose(speech: list, speech_rms: float, noise: list | None, snr_db: float | None) -> list:
    """[PAD_LEAD silence][speech][silence], optionally with noise over the whole clip."""
    total = int(CLIP_SECONDS * RATE)
    lead = int(PAD_LEAD * RATE)
    out = [0.0] * total
    sp = scale_rms(speech, speech_rms)
    for i, v in enumerate(sp):
        if lead + i < total:
            out[lead + i] = v
    if noise is not None:
        nz_rms = speech_rms * (10 ** (-snr_db / 20.0))
        nz = scale_rms(noise, nz_rms)
        for i in range(min(total, len(nz))):
            out[i] += nz[i]
    return out


# level id -> speech RMS (dBFS about -20 normal, about -32 quiet)
LEVELS = {"normal": 0.1, "quiet": 0.025}
# (level, noise, SNR dB): clean at normal level; room noise at 15 dB SNR when quiet.
COMBOS = [("normal", "clean", None), ("quiet", "room", 15.0)]
# tempo factor for the "long" variant (sox tempo: < 1 is slower, pitch kept). 0.4 = 2.5x longer.
LONG_TEMPO = 0.4


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    out_dir = sys.argv[1]
    os.makedirs(out_dir, exist_ok=True)
    rows = []
    total = int(CLIP_SECONDS * RATE)
    onset = PAD_LEAD

    def emit(kana: str, voice: str, expected: str, commands: str,
             level: str, noise: str, dur: str, samples: list, held: bool) -> None:
        fname = "%s__%s__%s__%s__%s.wav" % (voice, kana, level, noise, dur)
        write_wav(os.path.join(out_dir, fname), samples)
        rows.append({"file": fname, "voice": voice, "kana": kana, "expected_sound": expected,
                     "expected_commands": commands, "level": level, "noise": noise,
                     "held": "1" if held else "0", "dur": dur,
                     "onset_s": "%.3f" % (onset if expected else 0.0),
                     "duration_s": "%.3f" % CLIP_SECONDS})

    with tempfile.TemporaryDirectory() as work:
        for voice_id, voice in VOICES.items():
            for kana, (text, expected, commands) in list(SOUNDS.items()) + list(HELD.items()):
                speech = trim_leading(synth(text, voice, work))
                if not speech:
                    print("warning: no speech for", voice_id, kana, file=sys.stderr)
                    continue
                held = kana.endswith("_held")
                kid = kana.replace("_held", "")
                # Isolated TTS morae are ~100 ms; a spoken あ is nearer 250 ms. Taps are also made
                # longer by a pitch-preserving tempo change, so both lengths are tested.
                durations = [("native", speech)] if held else [
                    ("native", speech), ("long", stretch(speech, LONG_TEMPO, work))]
                for dur_id, sp in durations:
                    for level, noise_id, snr in COMBOS:
                        noise = room_noise(total, 5) if noise_id == "room" else None
                        samples = compose(sp, LEVELS[level], noise, snr)
                        emit(kid + ("_held" if held else ""), voice_id, expected, commands,
                             level, noise_id, dur_id, samples, held)
        # Non-speech clips: nothing should be emitted for these.
        emit("silence", "none", "", "", "none", "silence", "none", [0.0] * total, False)
        emit("room", "none", "", "", "none", "room", "none", scale_rms(room_noise(total, 9), 0.02), False)
        emit("hiss", "none", "", "", "none", "hiss", "none", scale_rms(hiss_noise(total, 13), 0.05), False)

    with open(os.path.join(out_dir, "manifest.tsv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()), delimiter="\t")
        w.writeheader()
        w.writerows(rows)
    print("wrote %d clips to %s" % (len(rows), out_dir))
    return 0


if __name__ == "__main__":
    sys.exit(main())

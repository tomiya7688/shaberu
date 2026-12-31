"""Shared helpers: manifest loading, output->sound mapping, scoring.

Labels: a i u e o n shi ya, plus "" for non-speech clips (silence / room / hiss).
Mapping is strict: a model output counts for a sound only if, after normalisation, it is one of
the spellings listed in MAP. Anything else is "unmapped" and counts as a miss.
"""
import csv
import os
import re
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
CLIPS16 = os.path.join(ROOT, "clips16k")
MANIFEST = os.path.join(CLIPS16, "manifest.tsv")
SOUNDS = ["a", "i", "u", "e", "o", "n", "shi", "ya"]
CONTROLS = ["a", "n", "o", "e", "ya"]

# Spellings accepted for each sound (hiragana / katakana / common kanji homophones / romaji / digits).
MAP = {
    "a": {"あ", "ア", "阿", "亜", "a"},
    "i": {"い", "イ", "医", "胃", "意", "i"},
    "u": {"う", "ウ", "宇", "雨", "u"},
    "e": {"え", "エ", "絵", "恵", "e"},
    "o": {"お", "オ", "尾", "雄", "o", "男", "緒"},
    "n": {"ん", "ン", "n", "nn", "撥"},
    "shi": {"し", "シ", "死", "詩", "四", "4", "shi", "si", "市", "獅子"},
    "ya": {"や", "ヤ", "矢", "八", "屋", "野", "ya", "8"},
}
_REV = {}
for _lab, _forms in MAP.items():
    for _f in _forms:
        _REV[_f] = _lab


def norm(text: str) -> str:
    """NFKC, lower-case, drop spaces/punctuation, drop long-vowel marks, collapse repeated chars."""
    t = unicodedata.normalize("NFKC", text or "").lower()
    t = re.sub(r"[\s\.,、。!?！？・〜~\-ー]", "", t)
    # collapse runs of a single repeated character ("ああ" -> "あ"), which also covers held vowels
    t = re.sub(r"(.)\1+", r"\1", t)
    return t


def to_label(text: str) -> str:
    """Return the sound label for a model output, '' for empty output, or '?' if unmapped."""
    n = norm(text)
    if not n:
        return ""
    if n not in _REV and n.endswith("っ"):  # あっ / えっ / おっ: glottal-stopped vowel
        n = n[:-1]
    return _REV.get(n, "?")


def load_manifest():
    rows = []
    with open(MANIFEST, encoding="utf-8") as f:
        for r in csv.DictReader(f, delimiter="\t"):
            rows.append(r)
    return rows


def score(results):
    """results: list of dicts with keys expected (label or ''), pred (label, '' or '?'),
    voice, kana, plus optional 'latency' (seconds from onset or None). Returns a summary dict."""
    per = {s: {"n": 0, "hit": 0, "conf": {}} for s in SOUNDS}
    fp_nonspeech = 0
    n_nonspeech = 0
    for r in results:
        exp = r["expected"]
        pred = r["pred"]
        if exp == "":
            n_nonspeech += 1
            if pred != "":
                fp_nonspeech += 1
            continue
        d = per[exp]
        d["n"] += 1
        if pred == exp:
            d["hit"] += 1
        d["conf"][pred] = d["conf"].get(pred, 0) + 1
    return {"per_sound": per, "nonspeech_n": n_nonspeech, "nonspeech_false_pos": fp_nonspeech}


def fmt_summary(s, controls_only=False):
    lines = []
    tot_n = tot_h = 0
    for snd in SOUNDS:
        d = s["per_sound"][snd]
        if d["n"] == 0:
            continue
        if controls_only and snd not in CONTROLS:
            continue
        tot_n += d["n"]
        tot_h += d["hit"]
        top = sorted(d["conf"].items(), key=lambda kv: -kv[1])[:3]
        topstr = ", ".join("%s:%d" % (k if k else "(empty)", v) for k, v in top)
        lines.append("  %-3s  %3d/%3d = %5.1f%%   outputs: %s" % (
            snd, d["hit"], d["n"], 100.0 * d["hit"] / d["n"], topstr))
    if tot_n:
        lines.append("  ALL %d/%d = %.1f%%" % (tot_h, tot_n, 100.0 * tot_h / tot_n))
    lines.append("  non-speech clips: %d, false positives: %d" % (
        s["nonspeech_n"], s["nonspeech_false_pos"]))
    return "\n".join(lines)


def read_wav16(path):
    import soundfile as sf
    data, sr = sf.read(path, dtype="float32")
    assert sr == 16000, sr
    return data

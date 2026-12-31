#!/usr/bin/env python3
"""Forced-align FLEURS utterances (CTC, espeak-cv wav2vec2 log-probs cached by fleurs_w2v_lp.py) to
open_jtalk phone sequences, then cut out the controls:
  a i u e o : single vowel phones (not part of sh+i or y+a)
  n         : N phone (moraic nasal ん)
  shi       : sh+i pair span
  ya        : y+a pair span
Writes:  downloads/fleurs/seg16k/*.wav (padded to 3 s with onset 0.5 s, like clips16k) and
         results/fleurs_segments.json (file, label, start/end frame, utterance id, speaker-free).
"""
import csv, json, os, re, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import common  # noqa
import numpy as np, soundfile as sf

ROOT = common.ROOT
FL = os.path.join(ROOT, "downloads", "commonvoice_ja")
SEG = os.path.join(FL, "seg16k"); os.makedirs(SEG, exist_ok=True)
OJT_DIC = "/var/lib/mecab/dic/open-jtalk/naist-jdic"
OJT_VOICE = "/usr/share/hts-voice/nitech-jp-atr503-m001/nitech_jp_atr503_m001.htsvoice"
vocab = None

# open_jtalk phone -> espeak-cv vocab token(s)
MAP = {"a": ["a"], "i": ["i"], "u": ["ɯ"], "e": ["e"], "o": ["o"], "N": ["ɴ"],
       "k": ["k"], "g": ["ɡ"], "s": ["s"], "z": ["z"], "sh": ["ɕ"], "j": ["dʑ"], "ch": ["tɕ"],
       "t": ["t"], "d": ["d"], "ts": ["ts"], "n": ["n"], "h": ["h"], "f": ["ɸ"], "b": ["b"],
       "p": ["p"], "m": ["m"], "y": ["j"], "r": ["ɾ"], "w": ["w"],
       "ky": ["kʲ"], "gy": ["ɡʲ"], "ny": ["nʲ"], "hy": ["ç"], "by": ["bʲ"], "py": ["pʲ"],
       "my": ["mʲ"], "ry": ["rʲ"]}
SKIP = {"sil", "pau", "cl"}


def phones_for(text):
    p = subprocess.run(["open_jtalk", "-x", OJT_DIC, "-m", OJT_VOICE, "-ot", "/dev/stdout", "-ow", "/dev/null"],
                       input=text.encode("utf-8"), capture_output=True)
    out = []
    for line in p.stdout.decode("utf-8", "replace").splitlines():
        m = re.match(r"^(\d+) (\d+) (\S+)", line)
        if not m or "^" not in line:
            continue
        ph = re.search(r"\^(.+?)-", m.group(3))
        ph = ph.group(1) if ph else None
        out.append((ph, int(m.group(1)), int(m.group(2))))
    return out


def ctc_align(lp, tokens, blank):
    """Viterbi CTC alignment. lp: (T,V) float; tokens: list of ids. Returns frame index per token's
    first and last emitting frame."""
    T = lp.shape[0]
    S = 2 * len(tokens) + 1
    ext = [blank] * S
    for i, t in enumerate(tokens):
        ext[2 * i + 1] = t
    NEG = -1e30
    dp = np.full((T, S), NEG, dtype=np.float64)
    bp = np.zeros((T, S), dtype=np.int32)
    dp[0, 0] = lp[0, ext[0]]
    if S > 1: dp[0, 1] = lp[0, ext[1]]
    for t in range(1, T):
        for s in range(S):
            cands = [(dp[t - 1, s], s)]
            if s >= 1: cands.append((dp[t - 1, s - 1], s - 1))
            if s >= 2 and ext[s] != blank and ext[s] != ext[s - 2]:
                cands.append((dp[t - 1, s - 2], s - 2))
            v, arg = max(cands)
            dp[t, s] = v + lp[t, ext[s]]
            bp[t, s] = arg
    s = S - 1 if S == 1 or dp[T - 1, S - 1] >= dp[T - 1, S - 2] else S - 2
    path = np.zeros(T, dtype=np.int32)
    for t in range(T - 1, -1, -1):
        path[t] = s
        s = bp[t, s]
    spans = {}
    for t in range(T):
        st = path[t]
        if st % 2 == 1:  # emitting a token
            k = (st - 1) // 2
            a, b = spans.get(k, (t, t))
            spans[k] = (min(a, t), max(b, t))
    return [spans.get(k) for k in range(len(tokens))]


def main():
    global vocab
    vocab = json.load(open(os.path.join(ROOT, "downloads", "w2v_espeak", "vocab.json"), encoding="utf-8"))
    blank = vocab["<pad>"]
    rows = list(csv.DictReader(open(os.path.join(FL, "subset.tsv"), encoding="utf-8"), delimiter="\t"))
    segs = []
    n_fail = 0
    global SPK
    SPK = {r["file"]: r["speaker"] for r in rows}
    for r in rows:
        name = r["file"]
        lp_path = os.path.join(ROOT, "results", "cv_lp", name.replace(".wav", ".npy"))
        if not os.path.exists(lp_path):
            n_fail += 1; continue
        lp = np.load(lp_path).astype(np.float64)
        ph = [(p, s, e) for (p, s, e) in phones_for(r["transcript"]) if p and p not in SKIP]
        toks, owner = [], []
        for i, (p, s, e) in enumerate(ph):
            for t in MAP.get(p, []):
                if t in vocab:
                    toks.append(vocab[t]); owner.append(i)
        if not toks or len(toks) > lp.shape[0]:
            n_fail += 1; continue
        spans = ctc_align(lp, toks, blank)
        # per phone index: frame span over its tokens
        pspan = {}
        for k, sp in enumerate(spans):
            if sp is None: continue
            i = owner[k]
            a, b = pspan.get(i, sp)
            pspan[i] = (min(a, sp[0]), max(b, sp[1]))
        names = [p for p, _, _ in ph]
        for i, (p, s, e) in enumerate(ph):
            if i not in pspan: continue
            label = None; span_ids = [i]
            prev = names[i - 1] if i > 0 else None
            nxt = names[i + 1] if i + 1 < len(names) else None
            if p == "i" and prev == "sh": continue      # part of shi pair (handled at sh)
            if p == "a" and prev == "y": continue       # part of ya pair (handled at y)
            if p in ("a", "i", "u", "e", "o"):
                if p == "i" and nxt is None: pass
                label = p
            elif p == "N":
                label = "n"
            elif p == "sh" and nxt == "i" and i + 1 in pspan:
                label = "shi"; span_ids = [i, i + 1]
            elif p == "y" and nxt == "a" and i + 1 in pspan:
                label = "ya"; span_ids = [i, i + 1]
            if label is None: continue
            a = min(pspan[j][0] for j in span_ids if j in pspan)
            b = max(pspan[j][1] for j in span_ids if j in pspan)
            segs.append({"utt": name, "label": label, "start_s": round(a * 0.02, 3), "end_s": round((b + 1) * 0.02, 3)})
    # cut audio into 3 s clips (onset 0.5 s), same layout as clips16k
    manifest = []
    for k, sg in enumerate(segs):
        audio, sr = sf.read(os.path.join(FL, "wav16k", sg["utt"]), dtype="float32")
        pad = 0.05
        a = max(0, int((sg["start_s"] - pad) * sr)); b = min(len(audio), int((sg["end_s"] + pad) * sr))
        piece = audio[a:b]
        if len(piece) > 2.5 * sr:
            continue
        clip = np.zeros(int(3.0 * sr), dtype=np.float32)
        lead = int(0.5 * sr)
        clip[lead:lead + len(piece)] = piece[: len(clip) - lead]
        fname = "seg%05d__%s__%s.wav" % (k, sg["label"], sg["utt"][:-4])
        sf.write(os.path.join(SEG, fname), clip, sr, subtype="PCM_16")
        manifest.append({"file": fname, "expected_sound": sg["label"], "utt": sg["utt"], "speaker": SPK[sg["utt"]],
                         "start_s": sg["start_s"], "end_s": sg["end_s"], "onset_s": "0.5",
                         "voice": "commonvoice", "kana": sg["label"], "held": "0", "dur": "native",
                         "level": "real", "noise": "real"})
    with open(os.path.join(ROOT, "results", "cv_segments.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    import collections
    print("utterances failed:", n_fail, "segments:", len(manifest))
    print(collections.Counter(m["expected_sound"] for m in manifest))


if __name__ == "__main__":
    main()

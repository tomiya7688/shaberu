# Build evaluation manifest from Common Voice ja (real human speech, CC0) + TTS utterances.
# Writes 16 kHz mono int16 wavs under data/audio and data/manifest.json.
import os, csv, json, random, subprocess, glob, re
import numpy as np, soundfile as sf, sys
csv_limit = 10**8
ROOT = "/tmp/claude-0/s/980649075994/scratchpad/words"
CV = "/home/user/voice-data"
AUD = os.path.join(ROOT, "data/audio"); os.makedirs(AUD, exist_ok=True)
rng = random.Random(1234)
TARGET_SENT = {  # sentence substring -> label used for human-in-sentence positives
    "ジャンプ": "big_jump", "とまれ": "stop", "止まれ": "stop"}
ALL_TRIG = ["ジャンプ", "とまれ", "止まれ", "ストップ", "ぴょん", "しゃがむ", "しゃがみ", "くるり", "振り向", "ふりむ", "止ま", "伏せ", "ジャンプ"]

def mp3_index():
    idx = {}
    for p in glob.glob(f"{CV}/cv/*/*/*.mp3"):
        idx[os.path.basename(p)] = p
    return idx

def decode(src, dst):
    # ffmpeg decodes untrusted mp3 data; output is a fresh wav we write.
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", src, "-ar", "16000", "-ac", "1", dst], check=True)
    x, sr = sf.read(dst, dtype="float32")
    return x

def read16(path):
    x, sr = sf.read(path, dtype="float32")
    assert sr == 16000
    return x

def save(name, x):
    p = os.path.join(AUD, name + ".wav")
    sf.write(p, np.clip(x, -1, 1).astype(np.float32), 16000, subtype="PCM_16")
    return p

def main():
    csv.field_size_limit(10**8)
    idx = mp3_index()
    rows = []
    with open(f"{CV}/transcript_ja_validated.tsv", encoding="utf-8") as f:
        for r in csv.DictReader(f, delimiter="\t"):
            rows.append((r["path"], r["sentence"]))
    avail = [(p, s) for p, s in rows if p in idx]
    print("validated rows", len(rows), "with local mp3", len(avail))
    # human sentences containing target words (for word spotting in context)
    human_pos = []
    for p, s in avail:
        for k, lab in TARGET_SENT.items():
            if k in s and not any(k2 in s for k2 in ["ストップ", "ジャンプ"] if k2 != k):
                human_pos.append((p, s, lab)); break
    # human negatives: sentences with no trigger-like substring at all
    human_neg = [(p, s) for p, s in avail if not any(t in s for t in ALL_TRIG)]
    rng.shuffle(human_neg)
    human_neg = human_neg[:400]
    human_pos = human_pos[:40]
    print("human_pos", len(human_pos), "human_neg", len(human_neg))
    man = []
    for i, (p, s, lab) in enumerate(human_pos):
        x = decode(idx[os.path.basename(p)], os.path.join(AUD, f"hp{i}.tmp.wav"))
        os.remove(os.path.join(AUD, f"hp{i}.tmp.wav"))
        path = save(f"human_pos_{i:03d}", x)
        man.append(dict(id=f"human_pos_{i:03d}", path=path, kind="human_sentence", label=lab, sentence=s, dur=len(x)/16000, noise="clean"))
    babble_src = []
    for i, (p, s) in enumerate(human_neg):
        x = decode(idx[os.path.basename(p)], os.path.join(AUD, "tmp.wav"))
        os.remove(os.path.join(AUD, "tmp.wav"))
        path = save(f"human_neg_{i:03d}", x)
        man.append(dict(id=f"human_neg_{i:03d}", path=path, kind="human_neg", label=None, sentence=s, dur=len(x)/16000, noise="clean"))
        babble_src.append(path)
    json.dump(man, open(os.path.join(ROOT, "data/manifest_human.json"), "w"), ensure_ascii=False, indent=1)
    json.dump(babble_src[:50], open(os.path.join(ROOT, "data/babble_pool.json"), "w"))
    print("wrote", len(man))

if __name__ == "__main__":
    main()

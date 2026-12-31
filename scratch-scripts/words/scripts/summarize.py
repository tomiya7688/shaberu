import json, sys, collections, numpy as np
sys.path.insert(0, "/tmp/claude-0/s/980649075994/scratchpad/words/scripts")
from evalcore import TARGETS, NEAR_TEXT
path = sys.argv[1]
R = json.load(open(path, encoding="utf-8"))
out = []
def P(s=""): out.append(s)
# 1. TTS positives
pos = [r for r in R if r["kind"] == "tts_pos"]
P("## TTS isolated command words (Piper ja x2 speakers, Piper kokoro, espeak-ng ja; 3 speeds each)")
P("Per-word trigger accuracy = first emitted target word equals the spoken word. Misses = no target emitted.\n")
conds = ["clean", "pink10", "pink0", "babble5"]
P("| word | " + " | ".join(conds) + " | all |"); P("|---|" + "---|"*(len(conds)+1))
for lab in TARGETS:
    row = []
    for c in conds + ["ALL"]:
        rs = [r for r in pos if r["label"] == lab and (c == "ALL" or r["cond"] == c)]
        ok = sum(r["pred"] == lab for r in rs)
        row.append(f"{100*ok/len(rs):.0f}% ({ok}/{len(rs)})")
    P(f"| {TARGETS[lab]} ({lab}) | " + " | ".join(row) + " |")
row = []
for c in conds + ["ALL"]:
    rs = [r for r in pos if c == "ALL" or r["cond"] == c]
    ok = sum(r["pred"] == r["label"] for r in rs)
    row.append(f"{100*ok/len(rs):.1f}% ({ok}/{len(rs)})")
P("| **all words** | " + " | ".join(row) + " |")
P()
# confusion (clean)
P("Confusion (clean, rows=spoken, cols=emitted first; 'none'=no target emitted):")
labs = list(TARGETS) + ["none"]
P("| spoken \\ emitted | " + " | ".join(labs) + " |"); P("|---|" + "---|"*len(labs))
for lab in TARGETS:
    rs = [r for r in pos if r["label"] == lab and r["cond"] == "clean"]
    cnt = collections.Counter((r["pred"] or "none") for r in rs)
    P(f"| {lab} | " + " | ".join(str(cnt.get(l, 0)) for l in labs) + " |")
P()
# per voice (clean)
P("Per voice (clean and all noise):")
voices = sorted(set(r["voice"] for r in pos))
P("| voice/speed | clean acc | all-noise acc |"); P("|---|---|---|")
for v in voices:
    a = [r for r in pos if r["voice"] == v and r["cond"] == "clean"]
    b = [r for r in pos if r["voice"] == v]
    P(f"| {v} | {100*sum(r['pred']==r['label'] for r in a)/len(a):.0f}% | {100*sum(r['pred']==r['label'] for r in b)/len(b):.0f}% |")
P()
# latency for correct triggers, TTS clean
lat = [1000*(r["trig_t"]-r["onset"]) for r in pos if r["pred"] == r["label"] and r["cond"] == "clean"]
if lat:
    P(f"Latency word onset -> decision (clean TTS, correct triggers, n={len(lat)}): median {np.median(lat):.0f} ms, p10 {np.percentile(lat,10):.0f}, p90 {np.percentile(lat,90):.0f} ms (decision = end of the 100 ms chunk in which the word first appears in the partial result)")
P()
# 2. false triggers on ordinary speech
neg_h = [r for r in R if r["kind"] == "human_neg"]
near = [r for r in R if r["kind"] == "tts_neg"]
hpos = [r for r in R if r["kind"] == "human_sentence"]
P("## False triggers")
for name, rs in [("Human speech without target words (Common Voice ja), clean", [r for r in neg_h if r["cond"]=="clean"]),
                 ("Human speech + pink 10 dB", [r for r in neg_h if r["cond"]=="pink10"]),
                 ("TTS near-miss words (other utterances), clean", [r for r in near if r["cond"]=="clean"]),
                 ("TTS near-miss + pink 10 dB", [r for r in near if r["cond"]=="pink10"]),
                 ("TTS near-miss + pink 0 dB", [r for r in near if r["cond"]=="pink0"]),
                 ("TTS near-miss + babble 5 dB", [r for r in near if r["cond"]=="babble5"])]:
    if not rs: continue
    fired = [r for r in rs if r["pred"]]
    dur = sum(r["dur"] for r in rs)
    P(f"- {name}: {len(fired)}/{len(rs)} clips fired ({100*len(fired)/len(rs):.1f}%), {len(fired)} triggers in {dur/60:.1f} min audio = {len(fired)/(dur/60):.2f} per minute. Words: " + str(dict(collections.Counter(r['pred'] for r in fired))))
# near-miss by word
P("\nNear-miss TTS triggering (clean, all voices):")
for k in sorted(set(r["id"].split("/")[1] for r in near)):
    rs = [r for r in near if r["id"].split("/")[1] == k and r["cond"] == "clean"]
    fired = collections.Counter(r["pred"] for r in rs if r["pred"])
    P(f"  {k} ({NEAR_TEXT[int(k[4:])]}): fired {sum(fired.values())}/{len(rs)} {dict(fired) if fired else ''}")
P()
# 3. human sentences containing target words (real speech)
P("## Real human speech containing target words (Common Voice sentences, word inside sentence)")
for cond in ["clean", "pink10"]:
    rs = [r for r in hpos if r["cond"] == cond]
    if not rs: continue
    ok = sum(r["pred"] == r["label"] for r in rs)
    fp = sum(1 for r in rs if r["pred"] and r["pred"] != r["label"])
    P(f"- {cond}: correct {ok}/{len(rs)} ({100*ok/len(rs):.0f}%), wrong-word trigger {fp}, nothing {sum(1 for r in rs if not r['pred'])}")
P()
P(f"Wall-clock real-time factor (all evals): {sum(r['wall'] for r in R)/sum(r['dur'] for r in R):.3f} (wall/audio)")
print("\n".join(out))

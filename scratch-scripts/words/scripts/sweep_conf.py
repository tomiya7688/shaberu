import json, collections, numpy as np
R = json.load(open("/tmp/claude-0/s/980649075994/scratchpad/words/results/vosk_conf_events.json", encoding="utf-8"))
def first(r, T):
    for lab, conf, t, s, e in sorted(r["events"], key=lambda z: z[2]):
        if conf >= T: return lab, t
    return None, None
confs = [e[1] for r in R for e in r["events"]]
print("conf quantiles (all word events):", np.round(np.percentile(confs, [5,25,50,75,95]), 3), "n=", len(confs))
print("T | TTS-pos acc clean | all-noise | human-neg clean fires/min | human-neg pink10 fires/min | near-miss clean fires | latency median ms (clean correct)")
for T in [0.0, 0.5, 0.7, 0.8, 0.9, 0.95]:
    pos = [r for r in R if r["kind"]=="tts_pos"]
    cl = [r for r in pos if r["cond"]=="clean"]
    acc_c = np.mean([first(r,T)[0]==r["label"] for r in cl])
    acc_a = np.mean([first(r,T)[0]==r["label"] for r in pos])
    hn = [r for r in R if r["kind"]=="human_neg"]
    hc = [r for r in hn if r["cond"]=="clean"]; hp = [r for r in hn if r["cond"]=="pink10"]
    fc = sum(first(r,T)[0] is not None for r in hc)/ (sum(r["dur"] for r in hc)/60)
    fp = sum(first(r,T)[0] is not None for r in hp)/ (sum(r["dur"] for r in hp)/60)
    nm = [r for r in R if r["kind"]=="tts_neg" and r["cond"]=="clean"]
    nf = sum(first(r,T)[0] is not None for r in nm)
    lat = [1000*(first(r,T)[1]-r["onset"]) for r in cl if first(r,T)[0]==r["label"]]
    print(f"{T} | {100*acc_c:.0f}% | {100*acc_a:.0f}% | {fc:.2f}/min | {fp:.2f}/min | {nf}/{len(nm)} | {np.median(lat) if lat else float('nan'):.0f}")
hpos = [r for r in R if r["kind"]=="human_sentence"]
print("human-in-sentence positives (clean), T=0.0/0.8:", [ (first(r,0)[0], first(r,0.8)[0], r["label"]) for r in hpos if r["cond"]=="clean"])

#!/usr/bin/env python3
"""Closed-set scoring with a CTC phoneme model (facebook/wav2vec2-xlsr-53-espeak-cv-ft, Apache-2.0).

For each clip: run the model once, then compute the CTC negative log-likelihood of each of the eight
target phoneme sequences and predict the lowest. No grammar tuning, no rejection (forced choice).
Also keeps the greedy-CTC phoneme string and all eight NLLs, so rejection can be analysed afterwards.
Usage: run_w2v_ctc.py [threads]
"""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import common  # noqa: E402
import numpy as np  # noqa: E402
import torch  # noqa: E402
import torch.nn.functional as F  # noqa: E402
from transformers import Wav2Vec2ForCTC  # noqa: E402

MODEL = os.path.join(common.ROOT, "downloads", "w2v_espeak")
# espeak-ng IPA phoneme tokens for each sound (Japanese: shi = ɕ i, ya = ja)
# Each sound may have several pronunciation variants; the score is the min NLL over variants.
# Variants are generic phonetic spellings (ɕ / s / ʃ for the sh sound; ja or j+a for や), chosen
# before looking at the scores; the greedy output showed the model emits s i and j e/ɛ.
TARGETS = {"a": [["a"]], "i": [["i"]], "u": [["u"]], "e": [["e"]], "o": [["o"]], "n": [["n"]],
           "shi": [["ɕ", "i"], ["s", "i"], ["ʃ", "i"]], "ya": [["ja"], ["j", "a"]]}
LP_DIR = os.path.join(common.ROOT, "results", "w2v_logprobs")


def main():
    threads = int(sys.argv[1]) if len(sys.argv) > 1 else 4
    torch.set_num_threads(threads)
    vocab = json.load(open(os.path.join(MODEL, "vocab.json"), encoding="utf-8"))
    inv = {v: k for k, v in vocab.items()}
    blank = vocab["<pad>"]
    model = Wav2Vec2ForCTC.from_pretrained(MODEL, local_files_only=True).eval()
    n_params = sum(p.numel() for p in model.parameters())
    rows = [r for r in common.load_manifest() if r["file"]]
    out = []
    t_all = time.perf_counter()
    for r in rows:
        audio = common.read_wav16(os.path.join(common.CLIPS16, r["file"])).astype(np.float32)
        audio = (audio - audio.mean()) / np.sqrt(audio.var() + 1e-7)  # do_normalize=true
        x = torch.from_numpy(audio)[None]
        c0 = time.process_time()
        w0 = time.perf_counter()
        with torch.inference_mode():
            logits = model(x).logits[0]
            lp = F.log_softmax(logits, dim=-1)
            T = lp.shape[0]
            nll = {}
            for lab, variants in TARGETS.items():
                best_v = None
                for toks in variants:
                    tgt = torch.tensor([[vocab[t] for t in toks]])
                    loss = float(F.ctc_loss(lp.unsqueeze(1), tgt, torch.tensor([T]), torch.tensor([len(toks)]),
                                            blank=blank, reduction="sum", zero_infinity=True))
                    best_v = loss if best_v is None else min(best_v, loss)
                nll[lab] = best_v
        os.makedirs(LP_DIR, exist_ok=True)
        np.save(os.path.join(LP_DIR, r["file"].replace(".wav", ".npy")), lp.numpy().astype(np.float16))
        wall = time.perf_counter() - w0
        cpu = time.process_time() - c0
        ids = logits.argmax(-1).tolist()
        greedy = []
        prev = None
        for i in ids:
            if i != prev and i != blank:
                greedy.append(inv[i])
            prev = i
        best = min(nll, key=nll.get)
        out.append({"file": r["file"], "voice": r["voice"], "kana": r["kana"], "held": r["held"],
                    "dur": r["dur"], "level": r["level"], "noise": r["noise"],
                    "expected": r["expected_sound"], "text": " ".join(greedy), "pred": best,
                    "decided_from": best, "nll": {k: round(v, 3) for k, v in nll.items()},
                    "frames": T, "cpu": round(cpu, 4), "wall": round(wall, 4), "lat": None})
    with open(os.path.join(common.ROOT, "results", "w2v_espeak_ctc_forced.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    print("wav2vec2-xlsr-53-espeak-cv-ft: %.1fM params, threads=%d, total wall %.1fs" % (
        n_params / 1e6, threads, time.perf_counter() - t_all))
    print(common.fmt_summary(common.score(out)))
    cpus = sorted(x["cpu"] for x in out)
    walls = sorted(x["wall"] for x in out)
    print("  CPU per 3 s clip: median=%.3fs p90=%.3fs" % (cpus[len(cpus) // 2], cpus[int(len(cpus) * .9)]))
    print("  wall per 3 s clip: median=%.3fs p90=%.3fs" % (walls[len(walls) // 2], walls[int(len(walls) * .9)]))


if __name__ == "__main__":
    main()

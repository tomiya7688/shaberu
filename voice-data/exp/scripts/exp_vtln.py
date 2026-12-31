#!/usr/bin/env python3
"""Train one feature variant on the clean Common Voice train split and score it.

Usage: exp_vtln.py <variant> [epochs]      variant in {base, vtln, base+vtln}
Writes /home/user/voice-data/exp/res_<variant>.json and prints the dev frame accuracy and the event-proxy metrics.
Training uses only Common Voice train (no augmentation, no VocalSet) so that variants are compared like for like.
"""
import json
import sys
import time

import numpy as np
import torch
import torch.nn as nn

sys.path.insert(0, "/tmp/claude-0/s/980649075994/scratchpad/exp")
import common as C  # noqa: E402

torch.set_num_threads(4)
variant = sys.argv[1]
epochs = int(sys.argv[2]) if len(sys.argv) > 2 else 6
use_sus = len(sys.argv) > 3 and sys.argv[3] == "sus"
tag = variant.replace("+", "_") + ("_sus" if use_sus else "") + ("" if C.CTX_MODE == "train" else "_" + C.CTX_MODE)


def load_split(name):
    z = np.load(f"{C.EXP}/{name}_P.npz")
    return z["P"], z["labels"], z["utt"]


def segments(utt):
    change = np.r_[True, utt[1:] != utt[:-1]]
    starts = np.flatnonzero(change)
    ends = np.r_[starts[1:], len(utt)]
    return list(zip(starts, ends))


def per_utt_feats(P, utt, fn):
    out = np.zeros((len(P), C.F.FEAT_DIM), dtype=np.float32)
    for s, e in segments(utt):
        out[s:e] = fn(P[s:e])
    return out


t0 = time.time()
P_tr, y_tr, u_tr = load_split("train")
P_dv, y_dv, u_dv = load_split("dev")
print("loaded", P_tr.shape, P_dv.shape, round(time.time() - t0, 1), flush=True)
# reference shape for VTLN (training speech only)
R = None
if "vtln" in variant:
    R = C.vtln_reference([P_tr[s:e] for s, e in segments(u_tr)])
    print("reference shape", np.round(R, 3).tolist(), flush=True)
if use_sus:
    z = np.load(f"{C.EXP}/sus_P.npz")
    P_tr = np.concatenate([P_tr, z["P"]])
    y_tr = np.concatenate([y_tr, z["labels"]])
    u_tr = np.concatenate([u_tr, z["utt"] + u_tr.max() + 1])
    print("with sustained tones", P_tr.shape, flush=True)



def featurise(P, utt):
    parts = []
    if "base" in variant:
        parts.append(C.base_feats(P))
    if "vtln" in variant:
        parts.append(per_utt_feats(P, utt, lambda Q: C.vtln_feats(Q, R)))
    return np.concatenate(parts, axis=1)


X_tr = featurise(P_tr, u_tr)
X_dv = featurise(P_dv, u_dv)
print("features", X_tr.shape, round(time.time() - t0, 1), flush=True)

mean = X_tr.mean(axis=0)
std = X_tr.std(axis=0) + 1e-6
Ctx = C.context_stack(((X_tr - mean) / std).astype(np.float32), u_tr)
idx = np.flatnonzero(y_tr >= 0)
counts = np.bincount(y_tr[idx], minlength=8).astype(np.float64)
weight = (counts.sum() / (8 * np.maximum(counts, 1))) ** 0.5
torch.manual_seed(0)
np.random.seed(0)
model = nn.Sequential(nn.Linear(Ctx.shape[1], 128), nn.ReLU(), nn.Linear(128, 64), nn.ReLU(), nn.Linear(64, 8))
batch = 1024
opt = torch.optim.Adam(model.parameters(), lr=2e-3)
steps = epochs * ((len(idx) + batch - 1) // batch)
sched = torch.optim.lr_scheduler.OneCycleLR(opt, max_lr=2e-3, total_steps=steps)
lossf = nn.CrossEntropyLoss(weight=torch.tensor(weight, dtype=torch.float32), label_smoothing=0.05)
yt = torch.from_numpy(y_tr.astype(np.int64))
for ep in range(epochs):
    model.train()
    perm = np.random.permutation(idx)
    tot = 0.0
    for s in range(0, len(perm), batch):
        ii = perm[s:s + batch]
        x = torch.from_numpy(Ctx[ii])
        loss = lossf(model(x), yt[ii])
        opt.zero_grad()
        loss.backward()
        opt.step()
        sched.step()
        tot += loss.item() * len(ii)
    print(f"epoch {ep + 1}/{epochs} loss {tot / len(perm):.4f} ({round(time.time() - t0)} s)", flush=True)

model.eval()
layers = [(m.weight.detach().numpy(), m.bias.detach().numpy()) for m in model if isinstance(m, nn.Linear)]
fn = C.make_fn(layers, mean.astype(np.float32), std.astype(np.float32))

# dev frame accuracy (labelled frames only), with per-class recall
dev_idx = np.flatnonzero(y_dv >= 0)
sub = dev_idx[::4]  # every 4th labelled frame keeps this fast
probs = fn(X_dv[sub], u_dv[sub])
pred = probs.argmax(1)
yd = y_dv[sub].astype(np.int64)
frame_acc = float((pred == yd).mean())
recall = {C.CLASS_NAMES[k]: round(float((pred[yd == k] == k).mean()), 3) for k in range(8) if (yd == k).any()}
print("dev frame acc", round(frame_acc, 4), "recall", recall, flush=True)

sets = C.load_eval()
featfn = lambda P: featurise(P, np.zeros(len(P), dtype=np.int32))  # noqa: E731
res = C.run_eval(featfn, fn, sets)
res.update({"variant": tag, "epochs": epochs, "dev_frame_acc": frame_acc, "dev_recall": recall,
            "train_secs": round(time.time() - t0)})
print(json.dumps(res, ensure_ascii=False), flush=True)
json.dump(res, open(f"{C.EXP}/res_{tag}.json", "w", encoding="utf-8"), ensure_ascii=False,
          indent=1)
arrs = {"mean": mean.astype(np.float32), "std": std.astype(np.float32), "n_layers": np.array(len(layers))}
for i, (w, b) in enumerate(layers):
    arrs[f"w{i}"] = w.astype(np.float32)
    arrs[f"b{i}"] = b.astype(np.float32)
np.savez(f"{C.EXP}/mlp_{tag}.npz", **arrs)

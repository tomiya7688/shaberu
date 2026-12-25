#!/usr/bin/env python3
"""Trains the frame classifier (MLP over 5 frames of context) and exports its weights as JSON.

Input per frame: the 25 features of features.py for the frame and for the frames at the lags of --context (in 30 ms
frames back; the default is features.CONTEXT). Dataset frames are on a 10 ms grid, so lag k reads grid row
idx - 3k; the first frame of an utterance is repeated. The game runs on consecutive 30 ms frames (lags 0..4). The
shipped v3 weights were trained with the default lags 0,3,6,9,12 (0 to 360 ms), so the game does not see the
training context. docs/voice-model-data.md records this mismatch and the evaluation of the options.
Output: 8 classes, see make_dataset.CLASS_NAMES (0 reject, 1 a, 2 i, 3 u, 4 e, 5 o, 6 n, 7 shi).
The lags are written to the weights file as context_steps; the game reads them from there.

Usage: train.py <dataset_dir> <out_json> [--hidden 128,64] [--epochs 8] [--train-splits train] [--eval dev]
                 [--context 0,3,6,9,12]
"""
import argparse
import json
import os
import sys

import numpy as np
import torch
import torch.nn as nn

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import features as F  # noqa: E402

CLASS_NAMES = ["reject", "a", "i", "u", "e", "o", "n", "shi"]
HOP_PER_STEP = 3  # 30 ms in 10 ms hops


def load(path):
    z = np.load(path)
    return {k: z[k] for k in z.files}


def context_index(utt, idx, lags=None):
    """Row indices of the context frames (lag order) for each frame in idx; clipped at the utterance start.
    lags are in 30 ms frames (one lag step = HOP_PER_STEP grid rows)."""
    lags = F.CONTEXT if lags is None else lags
    start = np.zeros(len(utt), dtype=np.int64)
    change = np.r_[True, utt[1:] != utt[:-1]]
    starts = np.flatnonzero(change)
    start[:] = starts[np.cumsum(change) - 1]
    cols = []
    for lag in lags:
        cols.append(np.maximum(idx - HOP_PER_STEP * lag, start[idx]))
    return np.stack(cols, axis=1)


def stack(feats_norm, ctx):
    return feats_norm[ctx].reshape(ctx.shape[0], -1)


def build_model(in_dim, hidden, n_out):
    layers = []
    d = in_dim
    for h in hidden:
        layers += [nn.Linear(d, h), nn.ReLU()]
        d = h
    layers.append(nn.Linear(d, n_out))
    return nn.Sequential(*layers)


def evaluate(model, feats_norm, labels, utt, idx_eval, n_cls, lags):
    model.eval()
    preds = []
    with torch.no_grad():
        for s in range(0, len(idx_eval), 8192):
            ii = idx_eval[s:s + 8192]
            x = torch.from_numpy(stack(feats_norm, context_index(utt, ii, lags)).astype(np.float32))
            preds.append(model(x).argmax(1).numpy())
    pred = np.concatenate(preds)
    y = labels[idx_eval].astype(np.int64)
    conf = np.zeros((n_cls, n_cls), dtype=np.int64)
    np.add.at(conf, (y, pred), 1)
    return conf


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dataset_dir")
    ap.add_argument("out_json")
    ap.add_argument("--hidden", default="128,64")
    ap.add_argument("--epochs", type=int, default=8)
    ap.add_argument("--batch", type=int, default=1024)
    ap.add_argument("--lr", type=float, default=2e-3)
    ap.add_argument("--train-splits", default="train")
    ap.add_argument("--eval", default="dev")
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--context", default=",".join(str(v) for v in F.CONTEXT))
    args = ap.parse_args()
    lags = [int(v) for v in args.context.split(",") if v != ""]
    torch.manual_seed(args.seed)
    np.random.seed(args.seed)
    torch.set_num_threads(4)

    hidden = [int(h) for h in args.hidden.split(",") if h]
    n_cls = len(CLASS_NAMES)
    tr = [load(os.path.join(args.dataset_dir, s + ".npz")) for s in args.train_splits.split(",")]
    feats, labels, utt, offset = [], [], [], 0
    for d in tr:
        feats.append(d["feats"])
        labels.append(d["labels"])
        utt.append(d["utt"] + offset)
        offset = utt[-1].max() + 1 if len(utt[-1]) else offset
    feats = np.concatenate(feats).astype(np.float32)
    labels = np.concatenate(labels)
    utt = np.concatenate(utt)
    mean = feats.mean(axis=0)
    std = feats.std(axis=0) + 1e-6
    fn = (feats - mean) / std

    idx_train = np.flatnonzero(labels >= 0)
    counts = np.bincount(labels[idx_train], minlength=n_cls).astype(np.float64)
    weight = (counts.sum() / (n_cls * np.maximum(counts, 1))) ** 0.5
    print("train frames", len(idx_train), "per class", counts.astype(int).tolist(), flush=True)

    in_dim = feats.shape[1] * len(lags)
    model = build_model(in_dim, hidden, n_cls)
    opt = torch.optim.Adam(model.parameters(), lr=args.lr)
    steps = args.epochs * ((len(idx_train) + args.batch - 1) // args.batch)
    sched = torch.optim.lr_scheduler.OneCycleLR(opt, max_lr=args.lr, total_steps=steps)
    lossf = nn.CrossEntropyLoss(weight=torch.tensor(weight, dtype=torch.float32), label_smoothing=0.05)

    ev = load(os.path.join(args.dataset_dir, args.eval + ".npz")) if args.eval else None
    for ep in range(args.epochs):
        model.train()
        perm = np.random.permutation(idx_train)
        total = 0.0
        for s in range(0, len(perm), args.batch):
            ii = perm[s:s + args.batch]
            x = torch.from_numpy(stack(fn, context_index(utt, ii, lags)))
            y = torch.from_numpy(labels[ii].astype(np.int64))
            loss = lossf(model(x), y)
            opt.zero_grad()
            loss.backward()
            opt.step()
            sched.step()
            total += loss.item() * len(ii)
        msg = f"epoch {ep + 1}/{args.epochs} loss {total / len(perm):.4f}"
        if ev is not None:
            e_feats = ((ev["feats"].astype(np.float32) - mean) / std)
            e_idx = np.flatnonzero(ev["labels"] >= 0)
            conf = evaluate(model, e_feats, ev["labels"], ev["utt"], e_idx, n_cls, lags)
            msg += f" | {args.eval} frame acc {np.trace(conf) / conf.sum():.4f}"
        print(msg, flush=True)

    if ev is not None:
        e_feats = ((ev["feats"].astype(np.float32) - mean) / std)
        e_idx = np.flatnonzero(ev["labels"] >= 0)
        conf = evaluate(model, e_feats, ev["labels"], ev["utt"], e_idx, n_cls, lags)
        print("confusion on", args.eval, "(rows = true, cols = predicted)")
        print("        " + " ".join("%7s" % c[:7] for c in CLASS_NAMES))
        for i, row in enumerate(conf):
            rec = row[i] / max(1, row.sum())
            print("%7s " % CLASS_NAMES[i][:7] + " ".join("%7d" % v for v in row) + "   recall %.3f" % rec)

    layers = []
    for m in model:
        if isinstance(m, nn.Linear):
            layers.append({"w": m.weight.detach().numpy().reshape(-1).tolist(),
                           "b": m.bias.detach().numpy().tolist(),
                           "out": m.out_features, "in": m.in_features})
    out = {"version": 1, "feat_dim": int(feats.shape[1]), "context_steps": lags,
           "mean": mean.tolist(), "std": std.tolist(), "layers": layers, "classes": CLASS_NAMES,
           "hidden": hidden}
    with open(args.out_json, "w", encoding="utf-8") as f:
        json.dump(out, f, separators=(",", ":"))
    print("wrote", args.out_json, os.path.getsize(args.out_json), "bytes")


if __name__ == "__main__":
    main()

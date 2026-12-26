#!/usr/bin/env python3
"""Trainer for the v5 recogniser (6 classes: reject, a, i, e, o, n), on the frames of build_open_dataset.py.

The context is the runtime history: lags 0,1,2,3,4 in 30 ms steps (0 to 120 ms), the same frames the game stacks
(VoiceInput cuts consecutive 30 ms frames; NeuralClassifier keeps the newest 5). The lag arithmetic is train.py's
context_index (one step = 3 rows of the 10 ms grid), so this file and train.py share the context code.

Usage: train_v5.py <dataset_dir> <out_json> [--hidden 128,64] [--epochs 6] [--eval dev] [--seed 0] [--oversample 1:4]
Only the train split is used for fitting and for the feature normalisation. dev is for monitoring and for choosing the
epoch count. The test split is never read here.
"""
import argparse
import json
import os
import sys

import numpy as np
import torch
import torch.nn as nn

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import train as T  # noqa: E402  (context_index, build_model)
import build_open_dataset as B  # noqa: E402

# Lags in 30 ms steps: the game's own consecutive frames (VoiceInput cuts consecutive 30 ms frames and
# NeuralClassifier keeps the newest five). features.CONTEXT still holds the shipped v3 lags (0,3,6,9,12), so it is
# not used here.
CONTEXT = [0, 1, 2, 3, 4]


def load(path):
    z = np.load(path)
    return {k: z[k] for k in z.files}


def evaluate(model, feats_norm, labels, utt, idx, n_cls):
    model.eval()
    preds = []
    with torch.no_grad():
        for s in range(0, len(idx), 16384):
            ii = idx[s:s + 16384]
            x = torch.from_numpy(T.stack(feats_norm, T.context_index(utt, ii, CONTEXT)))
            preds.append(model(x).argmax(1).numpy())
    pred = np.concatenate(preds)
    y = labels[idx].astype(np.int64)
    conf = np.zeros((n_cls, n_cls), dtype=np.int64)
    np.add.at(conf, (y, pred), 1)
    return conf


def report(conf, names, title):
    print(title, "frame accuracy %.4f" % (np.trace(conf) / conf.sum()), flush=True)
    print("        " + " ".join("%7s" % c[:7] for c in names))
    for i, row in enumerate(conf):
        print("%7s " % names[i][:7] + " ".join("%7d" % v for v in row) + "   recall %.3f" % (row[i] / max(1, row.sum())))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dataset_dir")
    ap.add_argument("out_json")
    ap.add_argument("--hidden", default="128,64")
    ap.add_argument("--epochs", type=int, default=6)
    ap.add_argument("--batch", type=int, default=1024)
    ap.add_argument("--lr", type=float, default=2e-3)
    ap.add_argument("--eval", default="dev")
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--threads", type=int, default=4)
    ap.add_argument("--oversample", default="", help="SOURCE:K, e.g. 1:4 repeats the VocalSet frames (source code 1) K times")
    ap.add_argument("--context", default="0,1,2,3,4", help="lags in 30 ms steps (consecutive frames: 0,1,2,...)")
    args = ap.parse_args()
    global CONTEXT
    CONTEXT = [int(v) for v in args.context.split(",")]
    torch.manual_seed(args.seed)
    np.random.seed(args.seed)
    torch.set_num_threads(args.threads)
    names = B.CLASS_NAMES
    n_cls = len(names)

    tr = load(os.path.join(args.dataset_dir, "train.npz"))
    assert tuple(tr["class_names"]) == tuple(names), "dataset classes differ from build_open_dataset.CLASS_NAMES"
    feats = tr["feats"].astype(np.float32)
    labels = tr["labels"]
    utt = tr["utt"]
    mean = feats.mean(axis=0)
    std = feats.std(axis=0) + 1e-6
    fn = (feats - mean) / std
    idx_train = np.flatnonzero(labels >= 0)
    if args.oversample:
        src_code, k = (int(v) for v in args.oversample.split(":"))
        extra = idx_train[tr["source"][idx_train] == src_code]
        idx_train = np.concatenate([idx_train] + [extra] * (k - 1))
        print("oversampled source", src_code, "x", k, "+%d frames" % (len(extra) * (k - 1)), flush=True)
    counts = np.bincount(labels[idx_train], minlength=n_cls).astype(np.float64)
    weight = (counts.sum() / (n_cls * np.maximum(counts, 1))) ** 0.5
    print("train frames", len(idx_train), "per class", dict(zip(names, counts.astype(int).tolist())), flush=True)

    hidden = [int(h) for h in args.hidden.split(",") if h]
    model = T.build_model(feats.shape[1] * len(CONTEXT), hidden, n_cls)
    opt = torch.optim.Adam(model.parameters(), lr=args.lr)
    steps = args.epochs * ((len(idx_train) + args.batch - 1) // args.batch)
    sched = torch.optim.lr_scheduler.OneCycleLR(opt, max_lr=args.lr, total_steps=steps)
    lossf = nn.CrossEntropyLoss(weight=torch.tensor(weight, dtype=torch.float32), label_smoothing=0.05)

    ev = load(os.path.join(args.dataset_dir, args.eval + ".npz")) if args.eval else None
    if ev is not None:
        e_feats = (ev["feats"].astype(np.float32) - mean) / std
        e_idx = np.flatnonzero(ev["labels"] >= 0)
    for ep in range(args.epochs):
        model.train()
        perm = np.random.permutation(idx_train)
        total = 0.0
        for s in range(0, len(perm), args.batch):
            ii = perm[s:s + args.batch]
            x = torch.from_numpy(T.stack(fn, T.context_index(utt, ii, CONTEXT)))
            y = torch.from_numpy(labels[ii].astype(np.int64))
            loss = lossf(model(x), y)
            opt.zero_grad()
            loss.backward()
            opt.step()
            sched.step()
            total += loss.item() * len(ii)
        msg = "epoch %d/%d loss %.4f" % (ep + 1, args.epochs, total / len(perm))
        if ev is not None:
            conf = evaluate(model, e_feats, ev["labels"], ev["utt"], e_idx, n_cls)
            msg += " | %s frame acc %.4f" % (args.eval, np.trace(conf) / conf.sum())
        print(msg, flush=True)
    if ev is not None:
        report(evaluate(model, e_feats, ev["labels"], ev["utt"], e_idx, n_cls), names, args.eval)

    layers = []
    for m in model:
        if isinstance(m, nn.Linear):
            layers.append({"w": m.weight.detach().numpy().reshape(-1).tolist(),
                           "b": m.bias.detach().numpy().tolist(),
                           "out": m.out_features, "in": m.in_features})
    out = {"version": 2, "feat_dim": int(feats.shape[1]), "context_steps": CONTEXT,
           "mean": mean.tolist(), "std": std.tolist(), "layers": layers, "classes": names,
           "hidden": hidden}
    with open(args.out_json, "w", encoding="utf-8") as f:
        json.dump(out, f, separators=(",", ":"))
    print("wrote", args.out_json, os.path.getsize(args.out_json), "bytes", flush=True)


if __name__ == "__main__":
    main()

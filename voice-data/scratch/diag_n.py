import csv, json, sys, os, collections
import numpy as np
sys.path.insert(0, '/home/user/voice-game/.worktrees/model/tools/train')
import features as F
import build_open_dataset as B
model = json.load(open(sys.argv[1]))
mean = np.array(model['mean'], dtype=np.float32); std = np.array(model['std'], dtype=np.float32)
L = [(np.array(l['w'], dtype=np.float32).reshape(l['out'], l['in']), np.array(l['b'], dtype=np.float32)) for l in model['layers']]
def forward(x):
    a = x
    for i, (w, b) in enumerate(L):
        a = a @ w.T + b
        if i < len(L) - 1: a = np.maximum(a, 0)
    return a
rows = [r for r in csv.DictReader(open('/home/user/voice-data/open/manifest.csv')) if r['split'] == 'test' and r['label'] in ('n', 'a') and r['core_start_s']]
rows = rows[:400]
res = collections.defaultdict(collections.Counter)
run_ok = collections.Counter()
for r in rows:
    x = B.read_wav(os.path.join('/home/user/voice-data/open', r['path']))
    fr = B.frame_matrix(x)
    c = B.centres(len(fr))
    f = ((F.features_from_frames(fr).astype(np.float32)) - mean) / std
    ctx = np.stack([np.concatenate([np.repeat(f[:1], k, 0), f[:len(f) - k]]) if k else f for k in range(5)], axis=1).reshape(len(f), -1)
    pred = forward(ctx).argmax(1)
    core = (c >= float(r['core_start_s'])) & (c <= float(r['core_end_s']))
    for p in pred[core]:
        res[r['label']][B.CLASS_NAMES[p]] += 1
    # runtime-like: consecutive 30 ms frames starting at clip start (every 3rd grid row, phases 0..2)
    cls_at = [B.CLASS_NAMES[p] for p in pred]
    for ph in range(3):
        rows_ = list(range(ph, len(pred), 3))
        seq = [cls_at[i] for i in rows_]
        run_ok[(r['label'], ph)] += int(any(seq[i] == r['label'] and seq[i+1] == r['label'] for i in range(len(seq) - 1)))
for k, v in res.items():
    tot = sum(v.values()); print('core frames of', k, 'n=', tot, {a: round(b / tot, 2) for a, b in v.most_common()})
for k, v in sorted(run_ok.items()):
    print('clips with 2 consecutive 30ms frames of', k[0], 'phase', k[1], v, '/', sum(1 for r in rows if r['label'] == k[0]))

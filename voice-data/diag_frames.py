import json, sys, csv, collections, numpy as np, soundfile as sf
sys.path.insert(0, '/home/user/voice-game/.worktrees/model/tools/train')
import features as F
model = json.load(open(sys.argv[1]))
mean = np.array(model['mean'], np.float32); std = np.array(model['std'], np.float32)
L = model['layers']; names = model['classes']
def fwd(x):
    a = x
    for i, l in enumerate(L):
        w = np.array(l['w'], np.float32).reshape(l['out'], l['in']); b = np.array(l['b'], np.float32)
        a = a @ w.T + b
        if i < len(L) - 1: a = np.maximum(a, 0)
    return a
rows = list(csv.DictReader(open('/home/user/voice-data/eval/test/manifest.tsv'), delimiter='\t'))
def game_preds(path):
    x, sr = sf.read(path, dtype='float32')
    if x.ndim > 1: x = x.mean(1)
    n = sr * 30 // 1000
    fr = np.stack([x[k*n:(k+1)*n] for k in range(len(x)//n)])
    f = F.features_from_rate_frames(fr, sr)          # game-style: consecutive 30 ms frames
    f = (f - mean) / std
    hist = []
    out = []
    for t in range(len(f)):
        hist.insert(0, f[t])
        h = (hist + [hist[-1]] * 5)[:5]
        x_ = np.concatenate(h).astype(np.float32)[None]
        out.append(fwd(x_)[0])
    return np.array(out)
stats = collections.defaultdict(lambda: collections.Counter())
for r in rows:
    if r['expected_sound'] not in ('a','i','u','e','o','n','shi'): continue
    lg = game_preds('/home/user/voice-data/eval/test/' + r['file'])
    pred = [names[i] for i in lg.argmax(1)]
    onset = int(float(r['onset_s']) / 0.03)
    win = pred[onset:onset + 12]        # first ~360 ms after onset
    exp = r['expected_sound']
    s = stats[exp]
    s['clips'] += 1
    s['frames_expected'] += sum(p == exp for p in win)
    s['frames'] += len(win)
    run = 0; ok = False
    for p in win:
        run = run + 1 if p == exp else 0
        if run >= 2: ok = True
    s['debounce_ok'] += ok
    s['first_pred_' + win[0] if win else 'none'] += 1
for k, s in stats.items():
    print(k, 'clips', s['clips'], 'frame-recall %.2f' % (s['frames_expected'] / max(1, s['frames'])), 'debounce-ok %.2f' % (s['debounce_ok'] / s['clips']))

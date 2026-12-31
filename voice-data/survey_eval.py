import json, csv, sys, numpy as np, collections
sys.path.insert(0, '/home/user/voice-game/.worktrees/model/tools/train')
import features as F
from make_dataset import decode_48k
from train import context_index, HOP_PER_STEP
model = json.load(open(sys.argv[1]))
mean = np.array(model['mean'], dtype=np.float32); std = np.array(model['std'], dtype=np.float32)
L = model['layers']
def fwd(x):
    a = x
    for i, l in enumerate(L):
        w = np.array(l['w'], dtype=np.float32).reshape(l['out'], l['in']); b = np.array(l['b'], dtype=np.float32)
        a = a @ w.T + b
        if i < len(L) - 1: a = np.maximum(a, 0)
    return a
segs = json.load(open('/tmp/claude-0/s/980649075994/scratchpad/modelsurvey/results/cv_segments.json'))
names = model['classes']
clip_cache = {}
rows = []
for s in segs:
    clip = 'common_voice_ja_' + s['utt'].split('_', 1)[1].replace('.wav', '') + '.mp3'
    if clip not in clip_cache:
        x = decode_48k('/home/user/voice-data/cv/test/ja_test_0/' + clip)
        fr = F.features_from_rate_frames(np.stack([x[k*480:k*480+1440] for k in range((len(x)-1440)//480+1)]), 48000)
        fn = ((fr - mean) / std).astype(np.float32)
        utt = np.zeros(len(fn), dtype=np.int64)
        ctx = context_index(utt, np.arange(len(fn)))
        logits = fwd(fn[ctx].reshape(len(fn), -1))
        lp = logits - np.log(np.exp(logits - logits.max(1, keepdims=True)).sum(1, keepdims=True)) - logits.max(1, keepdims=True)
        clip_cache = {clip: lp}
    lp = clip_cache[clip]
    # 10 ms hop frames; window centre times: k*0.01 + 0.015
    t0 = s['start_s'] - 0.015; t1 = s['end_s'] + 0.015
    ks = [k for k in range(len(lp)) if t0 <= k * 0.01 + 0.015 <= t1] or [int(s['start_s'] / 0.01)]
    seg = lp[ks].mean(axis=0)
    cls7 = [i for i in range(len(names)) if names[i] != 'reject']
    pred7 = names[max(cls7, key=lambda i: seg[i])]
    rows.append((s['expected_sound'], pred7))
ctrl = {'a', 'n', 'o', 'e'}
for label, sel in [('controls a,n,o,e', lambda e: e in ctrl), ('all segment types', lambda e: True), ('i,u,shi', lambda e: e in {'i','u','shi'})]:
    r = [(e, p) for e, p in rows if sel(e)]
    acc = np.mean([e == p for e, p in r])
    print('%-20s n=%d closed-set acc %.1f%%' % (label, len(r), 100 * acc))
per = collections.defaultdict(lambda: [0, 0])
for e, p in rows: per[e][0] += e == p; per[e][1] += 1
print({k: '%d/%d' % tuple(v) for k, v in per.items()})

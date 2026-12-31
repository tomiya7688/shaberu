import json, sys, wave, numpy as np, collections
sys.path.insert(0, '/home/user/voice-game/.worktrees/model/tools/train')
import features as F, build_open_dataset as B
model = json.load(open(sys.argv[1]))
mean = np.array(model['mean'], dtype=np.float32); std = np.array(model['std'], dtype=np.float32)
L = [(np.array(l['w'], dtype=np.float32).reshape(l['out'], l['in']), np.array(l['b'], dtype=np.float32)) for l in model['layers']]
def forward(x):
    a = x
    for i, (w, b) in enumerate(L):
        a = a @ w.T + b
        if i < len(L) - 1: a = np.maximum(a, 0)
    return a
def wav48(p):
    w = wave.open(p); n = w.getnframes(); x = np.frombuffer(w.readframes(n), dtype='<i2').astype(np.float64) / 32768.0
    return x
M = F.resample_matrix(1440, 48000.0)
names = sys.argv[2].split(',')
for nm in names:
    p = '/home/user/voice-data/eval/test/' + nm
    x = wav48(p)
    # 30 ms frames at 48 kHz on a 10 ms grid, decimated to 16 kHz as the game does, then features
    n = (len(x) - 1440) // 480 + 1
    idx = np.arange(1440)[None, :] + 480 * np.arange(n)[:, None]
    fr = x[idx]
    f = (F.features_from_rate_frames(fr, 48000.0).astype(np.float32) - mean) / std
    ctx = np.stack([np.concatenate([np.repeat(f[:1], k, 0), f[:len(f) - k]]) if k else f for k in range(5)], axis=1).reshape(len(f), -1)
    pred = forward(ctx).argmax(1)
    print(nm, ' '.join(B.CLASS_NAMES[p][0] for p in pred))
    rms = np.sqrt((fr * fr).mean(1))
    print('   rms dB', ' '.join('%d' % (20*np.log10(r+1e-9)) for r in rms[::2]))

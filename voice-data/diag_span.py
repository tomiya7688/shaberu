import sys, csv, collections, numpy as np, soundfile as sf
sys.argv = ['x', '/home/user/voice-data/model_v1.json']
exec(open('/home/user/voice-data/diag_frames.py').read().split('stats = collections')[0])
st = collections.defaultdict(lambda: collections.Counter())
for r in rows:
    exp = r['expected_sound']
    if exp not in ('a','i','u','e','o','n','shi') or r['level'] != 'normal': continue
    x, sr = sf.read('/home/user/voice-data/eval/test/' + r['file'], dtype='float32')
    if x.ndim > 1: x = x.mean(1)
    n = sr * 30 // 1000
    rms = np.array([np.sqrt(np.mean(x[k*n:(k+1)*n]**2)) for k in range(len(x)//n)])
    act = np.flatnonzero(rms[:60] > 0.02)   # first 1.8 s
    if len(act) == 0: st[exp]['no_energy'] += 1; continue
    a0, a1 = act[0], act[-1]
    lg = game_preds('/home/user/voice-data/eval/test/' + r['file'])
    pred = [names[i] for i in lg.argmax(1)]
    span = pred[a0:a1+1]
    st[exp]['clips'] += 1
    st[exp]['span_frames'] += len(span)
    st[exp]['hit'] += sum(p == exp for p in span)
    st[exp]['span_len_sum'] += len(span)
    st[exp]['cut_has_expected'] += any(p == exp for p in span)
for k, s in st.items():
    print(k, 'clips', s['clips'], 'mean span frames %.1f' % (s['span_len_sum'] / max(1, s['clips'])), 'in-span recall %.2f' % (s['hit'] / max(1, s['span_frames'])), 'any-frame %.2f' % (s['cut_has_expected'] / max(1, s['clips'])))

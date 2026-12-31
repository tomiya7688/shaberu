import sys, csv, json, numpy as np, soundfile as sf
sys.argv = ['x', '/home/user/voice-data/model_v1.json']
exec(open('/home/user/voice-data/diag_frames.py').read().split('stats = collections')[0])
def span_data(manifest_dir):
    rs = list(csv.DictReader(open(manifest_dir + '/manifest.tsv'), delimiter='\t'))
    X, Y, C = [], [], []
    for r in rs:
        exp = r['expected_sound']
        if exp not in ('a','i','u','e','o','n','shi') or r['level'] != 'normal': continue
        x, sr = sf.read(manifest_dir + '/' + r['file'], dtype='float32')
        if x.ndim > 1: x = x.mean(1)
        n = sr * 30 // 1000
        rms = np.array([np.sqrt(np.mean(x[k*n:(k+1)*n]**2)) for k in range(len(x)//n)])
        act = np.flatnonzero(rms[:60] > 0.02)
        if len(act) == 0: continue
        a0, a1 = act[0], act[-1]
        lg = game_preds(manifest_dir + '/' + r['file'])
        for t in range(a0, a1+1):
            X.append(lg[t]); Y.append(names.index(exp)); C.append(r['file'])
    return np.array(X), np.array(Y)
if __name__ == '__main__':
    import pickle
    Xd, Yd = span_data('/home/user/voice-data/eval/dev')
    Xt, Yt = span_data('/home/user/voice-data/eval/test')
    pickle.dump((Xd, Yd, Xt, Yt), open('/home/user/voice-data/span_logits_v1.pkl', 'wb'))
    print('dev frames', len(Xd), 'test frames', len(Xt))

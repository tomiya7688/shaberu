import sys, csv, pickle, numpy as np, soundfile as sf
MP, TAG = sys.argv[1], sys.argv[2]
sys.argv = ['x', MP]
exec(open('/home/user/voice-data/diag_frames.py').read().split('stats = collections')[0])
def span_data(d):
    X, Y = [], []
    for r in csv.DictReader(open(d + '/manifest.tsv'), delimiter='\t'):
        exp = r['expected_sound']
        if exp not in ('a','i','u','e','o','n','shi') or r['level'] != 'normal': continue
        x, sr = sf.read(d + '/' + r['file'], dtype='float32')
        if x.ndim > 1: x = x.mean(1)
        n = sr * 30 // 1000
        rms = np.array([np.sqrt(np.mean(x[k*n:(k+1)*n]**2)) for k in range(len(x)//n)])
        act = np.flatnonzero(rms[:60] > 0.02)
        if len(act) == 0: continue
        lg = game_preds(d + '/' + r['file'])
        for t in range(act[0], act[-1]+1):
            X.append(lg[t]); Y.append(names.index(exp))
    return np.array(X), np.array(Y)
def reject(d):
    R = []
    for r in csv.DictReader(open(d + '/manifest.tsv'), delimiter='\t'):
        if r['expected_sound'] == '' :
            R.append(game_preds(d + '/' + r['file'])[::2])
    return np.concatenate(R)
Xd, Yd = span_data('/home/user/voice-data/eval/dev')
Rd = reject('/home/user/voice-data/eval/dev')
pickle.dump((Xd, Yd, Rd), open(f'/home/user/voice-data/quick_{TAG}.pkl', 'wb'))
p = Xd.argmax(1)
print(TAG, 'dev span balanced recall %.3f' % np.mean([(p[Yd==c]==c).mean() for c in range(1,8)]),
      'dev reject sound-FP %.3f' % (Rd.argmax(1)!=0).mean(), 'n_reject', len(Rd))

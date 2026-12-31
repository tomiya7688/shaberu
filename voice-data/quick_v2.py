import sys, pickle, numpy as np, subprocess
mp, tag = sys.argv[1], sys.argv[2]
subprocess.run([sys.executable, '/home/user/voice-data/dev_reject_gen.py', mp, f'/home/user/voice-data/dev_reject_{tag}.pkl'], check=True)
import importlib
sys.argv = ['x', mp]
exec(open('/home/user/voice-data/span_logits.py').read().split("if __name__")[0])
Xd, Yd = span_data('/home/user/voice-data/eval/dev')
Xt, Yt = span_data('/home/user/voice-data/eval/test')
Rd = pickle.load(open(f'/home/user/voice-data/dev_reject_{tag}.pkl', 'rb'))
def bal(X,Y): p=X.argmax(1); return np.mean([(p[Y==c]==c).mean() for c in range(1,8)])
print(tag, 'dev span balanced recall %.3f' % bal(Xd,Yd), 'dev reject sound-FP rate %.3f' % (Rd.argmax(1)!=0).mean(), 'test span balanced recall %.3f' % bal(Xt,Yt))

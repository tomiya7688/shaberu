import sys, numpy as np
sys.path.insert(0,'.')
import common as C
z=np.load(C.EXP+'/train_P.npz'); P=z['P'][:200000]; u=z['utt'][:200000]
R=C.vtln_reference([P])
print('R', np.round(R,2))
sets=C.load_eval()
for r,Pc in sets['test'][:6]:
    f=C.vtln_feats(Pc,R)
    v=C.voiced_mask(Pc)>0
    print(r['file'][:14], r['voice'], 'voiced frames', int(v.sum()), 'feat mean', np.round(f[v,:24].mean(0)[:4],2))

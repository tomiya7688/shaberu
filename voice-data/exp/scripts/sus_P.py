import sys, numpy as np, soundfile as sf
sys.path.insert(0, '/home/user/voice-game/.worktrees/model/tools/train')
import make_sustained as S
import make_dataset as M
sys.path.insert(0,'.')
import pspec as PS
HOLD = ['f3','f7','m2','m9']
rows = [r for r in S.tones('/home/user/voice-data/vocalset/long') if r['singer'] not in HOLD]
print('tones', len(rows), flush=True)
Ps, labs, utts, spk = [], [], [], []
spk_ids = {s:i for i,s in enumerate(sorted({r['singer'] for r in rows}))}
for ui, r in enumerate(rows):
    x = S.load_48k(r['path'])
    a, b = S.steady_bounds(x)
    fr = M.frames_48k(x)
    P = PS.power16(fr @ PS.RS.T)
    centres = np.arange(len(fr)) * S.HOP + S.WIN / 2
    rms = np.sqrt(np.mean(fr ** 2, axis=1))
    lab = np.full(len(fr), -1, dtype=np.int8)
    lab[(centres >= a) & (centres < b) & (rms > 0.01)] = S.VOWEL_CLASS[r['vowel']]
    Ps.append(P); labs.append(lab); utts.append(np.full(len(fr), ui, dtype=np.int32)); spk.append(np.full(len(fr), spk_ids[r['singer']], dtype=np.int16))
np.savez('/home/user/voice-data/exp/sus_P.npz', P=np.concatenate(Ps), labels=np.concatenate(labs), utt=np.concatenate(utts), speaker=np.concatenate(spk))
print('saved', sum(len(p) for p in Ps), flush=True)

import sys, csv, numpy as np, soundfile as sf, pickle
sys.argv = ['x', '/home/user/voice-data/model_v1.json']
exec(open('/home/user/voice-data/diag_frames.py').read().split('stats = collections')[0])
rs = list(csv.DictReader(open('/home/user/voice-data/eval/dev/manifest.tsv'), delimiter='\t'))
R = []
for r in rs:
    if r['expected_sound'] not in ('', 'none', 'nothing') and r['expected_sound'] not in ('-',):
        pass
    if not (r['expected_sound'] in ('', 'none') or r['file'].startswith(('speech__', 'silence', 'room', 'hiss'))):
        continue
    lg = game_preds('/home/user/voice-data/eval/dev/' + r['file'])
    R.append(lg[::2])
R = np.concatenate(R)
pickle.dump(R, open('/home/user/voice-data/dev_reject_logits_v1.pkl', 'wb'))
print('dev reject frames', len(R))

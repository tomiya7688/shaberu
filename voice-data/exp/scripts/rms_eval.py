import csv, os, numpy as np, scipy.io.wavfile as wf
DATA='/home/user/voice-data'
out={}
for tag in ['test','m_final','m_testspeech']:
    d=f'{DATA}/eval/{tag}'
    for r in csv.DictReader(open(f'{d}/manifest.tsv',encoding='utf-8'),delimiter='\t'):
        _,x=wf.read(f'{d}/{r["file"]}')
        x=x.astype(np.float64)/32768.0
        n=(len(x)//1440)
        fr=x[:n*1440].reshape(n,1440)   # game frames: 30 ms non-overlapping at 48 kHz from clip start
        out[tag+'__'+r['file'].replace('/','__')]=np.sqrt((fr**2).mean(1))
np.savez('/home/user/voice-data/exp/eval_rms.npz', **out)
print(len(out))

import time, subprocess, numpy as np, torch, pyopenjtalk, csv
from transformers import AutoModelForCTC
t0=time.time()
m = AutoModelForCTC.from_pretrained("prj-beatrice/japanese-hubert-base-phoneme-ctc-v4")
m.eval(); print("loaded", time.time()-t0, type(m).__name__)
def decode(path):
    out = subprocess.run(["ffmpeg","-v","error","-i",path,"-f","f32le","-ac","1","-ar","16000","-"],capture_output=True,check=True).stdout
    return np.frombuffer(out,dtype=np.float32)
rows=list(csv.DictReader(open('transcript_ja_dev.tsv',encoding='utf-8'),delimiter='\t',quoting=csv.QUOTE_NONE))[:5]
for r in rows:
    p=f"cv/dev/ja_dev_0/{r['path']}"
    t=time.time(); x=decode(p); 
    with torch.no_grad():
        inp=torch.tensor((x-x.mean())/(x.std()+1e-7))[None]
        lg=m(inp).logits
    print(len(x)/16000, lg.shape, time.time()-t, r['sentence'], pyopenjtalk.g2p(r['sentence']))
print(m.config.vocab_size if hasattr(m.config,'vocab_size') else '')

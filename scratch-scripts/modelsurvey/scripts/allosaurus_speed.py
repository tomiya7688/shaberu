import sys, time, glob, torch
_orig = torch.load
def _load(*a, **k):
    k.setdefault("weights_only", False)
    return _orig(*a, **k)
torch.load = _load
from allosaurus.app import read_recognizer
m = read_recognizer("latest")
files = sorted(glob.glob(sys.argv[1] + "/*native.wav"))[:4]
for f in files:
    t = time.time(); out = m.recognize(f, "jpn"); print(f.split("/")[-1][:40], repr(out), round(time.time() - t, 2), "s")

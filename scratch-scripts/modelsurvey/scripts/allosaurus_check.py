import sys, time, torch
_orig = torch.load
def _load(*a, **k):
    k.setdefault("weights_only", False)  # trusted: the allosaurus v1.0 release checkpoint
    return _orig(*a, **k)
torch.load = _load
from allosaurus.app import read_recognizer
t = time.time(); m = read_recognizer("latest"); print("load", round(time.time() - t, 2))
t = time.time(); out = m.recognize(sys.argv[1], "jpn"); print(repr(out)); print("decode", round(time.time() - t, 3))

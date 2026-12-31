import sys, time
sys.path.insert(0, '/tmp/claude-0/s/980649075994/scratchpad/exp')
import common as C
t=time.time()
sets = C.load_eval()
fn = C.load_json_model('/home/user/voice-data/model_v3.json')
res = C.run_eval(C.base_feats, fn, sets)
print('v3 (shipped) proxy:', res)
print('secs', round(time.time()-t,1))

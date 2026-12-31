import csv, subprocess, sys, os
man, ev, tag = sys.argv[1], sys.argv[2], sys.argv[3]
rows = list(csv.DictReader(open(man, encoding='utf-8'), delimiter='\t'))
ev_lines = open(ev, encoding='utf-8').read().splitlines()
hdr, body = ev_lines[0], ev_lines[1:]
for dur in ['0.2s', '0.3s', '0.5s']:
    sub = [r for r in rows if r['dur'] == dur]
    names = set(r['file'] for r in sub)
    keep = [hdr]; kept = set()
    for ln in body:
        f = ln.split('\t')
        if f[0] == 'clip':
            if f[1] in names: keep.append(ln); kept.add(f[1])
        else: keep.append(ln)
    sub = [r for r in sub if r['file'] in kept]
    d = f'/home/user/voice-data/eval/split_{tag}_{dur}'; os.makedirs(d, exist_ok=True)
    with open(d + '/manifest.tsv', 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()), delimiter='\t'); w.writeheader(); w.writerows(sub)
    open(d + '/events.tsv', 'w', encoding='utf-8').write('\n'.join(keep) + '\n')
    out = subprocess.run(['python3', '/home/user/voice-game/.worktrees/model/tools/mic_harness/analyze.py', d + '/manifest.tsv', d + '/events.tsv'], capture_output=True, text=True).stdout
    acc = [l for l in out.splitlines() if 'Sound accuracy' in l]
    ctrl = [l for l in out.splitlines() if l.startswith('| ') and '|' in l]
    print(tag, dur, acc, '\n   ', '\n    '.join(ctrl[:7]))
    lat = [l for l in out.splitlines() if l.startswith('| ') and 'p50' not in l][:0]

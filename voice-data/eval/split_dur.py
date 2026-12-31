import csv, subprocess, sys
s = sys.argv[1]
base = f'/home/user/voice-data/eval/m_{s}'
rows = list(csv.DictReader(open(base + '/manifest.tsv', encoding='utf-8'), delimiter='\t'))
ev_lines = open(base + '/events_v3.tsv', encoding='utf-8').read().splitlines()
hdr, body = ev_lines[0], ev_lines[1:]
for dur in ['0.2s', '0.3s', '0.5s', 'dur-na']:
    sub = [r for r in rows if (r['dur'] == dur or (dur == 'dur-na' and r['dur'] not in ('0.2s', '0.3s', '0.5s')))]
    if not sub: continue
    names = set(r['file'] for r in sub)
    keep_clips = []
    keep = [hdr]
    for ln in body:
        f = ln.split('\t')
        if f[0] == 'clip':
            if f[1] in names:
                keep.append(ln); keep_clips.append(f[1])
        else:
            keep.append(ln)
    sub = [r for r in rows if r['file'] in set(keep_clips)]
    d = f'{base}_{dur}'
    import os; os.makedirs(d, exist_ok=True)
    with open(d + '/manifest.tsv', 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()), delimiter='\t'); w.writeheader(); w.writerows(sub)
    open(d + '/events.tsv', 'w', encoding='utf-8').write('\n'.join(keep) + '\n')
    out = subprocess.run(['python3', '/home/user/voice-game/.worktrees/model/tools/mic_harness/analyze.py', d + '/manifest.tsv', d + '/events.tsv'], capture_output=True, text=True).stdout
    print(s, dur, [l for l in out.splitlines() if 'Sound accuracy' in l or 'Command accuracy' in l or 'warning' in l])
    print('\n'.join(l for l in out.splitlines() if l.startswith('| ') )[:900])

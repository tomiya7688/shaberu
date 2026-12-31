import re, ast, sys
rep = sys.argv[1]
sec = None; cl = []
for line in open(rep, encoding='utf-8'):
    if line.startswith('## '): sec = line
    m = re.match(r"- (\S+): sounds (\[.*?\])", line)
    if m and 'False triggers' in (sec or ''): cl.append((m.group(1), len(ast.literal_eval(m.group(2)))))
sp = [n for n in cl if 'speech__' in n[0]]
ns = [n for n in cl if 'speech__' not in n[0]]
print('speech clips', 120, 'with events', len(sp), 'events', sum(n for _, n in sp), 'per second %.2f' % (sum(n for _, n in sp) / (120 * 4.0)), '| non-speech clips with events', len(ns), sum(n for _, n in ns))

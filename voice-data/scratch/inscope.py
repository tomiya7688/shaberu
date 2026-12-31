import sys
def inscope(path):
    tbl = []
    started = False
    for l in open(path, encoding='utf-8'):
        if l.startswith('| expected'):
            started = True
        if started:
            if not l.startswith('|'):
                break
            tbl.append([c.strip() for c in l.strip().strip('|').split('|')])
    hdr = tbl[0]
    diag = den = 0
    for c in tbl[2:]:
        if c[0] in ('a', 'i', 'e', 'o', 'n', 'ya'):
            diag += int(c[hdr.index(c[0], 2)]); den += int(c[1])
    return diag, den, 100.0 * diag / den
for p in sys.argv[1:]:
    print(p, '%d/%d = %.1f%%' % inscope(p))

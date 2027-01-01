from girl import *   # Layer, put, C, N, LINE, Artwork, Image, ImageDraw, ImageFont
BODY, LIGHT, SHADE, DEEP = C('46b7d6'), C('a6ecf7'), C('2f86a8'), C('23607e')
BEZEL, SCR, SCR2 = C('141a2c'), C('0d2a2a'), C('123836')
EYEC, EYEH, AMB, AMBD = C('8dffc4'), C('e6fff2'), C('ffc54d'), C('b9791f')
ORG, ORGD, RED, MET, METD = C('ff9f43'), C('c96f22'), C('ff5b5b'), C('aab3c8'), C('56607a')
SX0, SX1, SW, SH = 17, 46, 30, 20

def screen(pose, top):
    """The picture on the tube: eyes are lit shapes, the mouth is a sound waveform; then scanlines and glass."""
    sc = Image.new('RGBA', (SW, SH), SCR); d = ImageDraw.Draw(sc)
    d.ellipse((2, 1, SW-3, SH-2), fill=SCR2)  # the tube is brighter in the middle
    lit = Image.new('RGBA', (SW, SH)); l = ImageDraw.Draw(lit)
    for x in (6, 19):
        if pose == 'jump': l.line([(x, 8), (x+2, 5), (x+5, 8)], EYEC, 2)
        elif pose == 'crouch': l.line([(x, 7), (x+5, 7)], EYEC, 1)
        else:
            h = (3, 11) if pose == 'stop' else (4, 10)
            l.rounded_rectangle((x, h[0], x+4, h[1]), 2, fill=EYEC); l.point((x+3, h[0]+1), fill=EYEH)
    wave = {'idle': [0,0,-1,1,-2,2,-1,1,0,0], 'run1': [0,-1,2,-2,1,-1,2,-2,1,0], 'run2': [0,1,-1,1,-2,2,-1,1,-1,0],
            'jump': [0,-2,3,-3,3,-3,3,-3,2,0], 'crouch': [0]*10, 'stop': [0]*10}[pose]
    base = 15
    pts = [(6 + i*2, base + v) for i, v in enumerate(wave)]
    l.line(pts, AMB, 1)
    if pose == 'jump': l.line([(x, y+1) for x, y in pts], AMBD, 1)
    # glow: lit pixels bleed into the dark screen around them
    lp, sp = lit.load(), sc.load()
    for y in range(SH):
        for x in range(SW):
            if lp[x, y][3]: continue
            near = [lp[x+a, y+b] for a, b in ((1,0),(-1,0),(0,1),(0,-1)) if 0 <= x+a < SW and 0 <= y+b < SH and lp[x+a, y+b][3]]
            if near:
                n, s = near[0], sp[x, y]
                sp[x, y] = tuple((s[i]*2 + n[i]) // 3 for i in range(3)) + (255,)
    sc.alpha_composite(lit)
    sp = sc.load()
    for y in range(SH):
        for x in range(SW):
            r, g, b, a = sp[x, y]
            if y % 2 == 1: r, g, b = int(r*.68), int(g*.68), int(b*.68)          # scanlines
            if 0 <= (x + y*1) - 5 <= 3 and y < 9: r, g, b = min(255, r+46), min(255, g+58), min(255, b+66)  # glass glare
            if (x in (0, SW-1)) and (y in (0, SH-1)): r, g, b = BEZEL[:3]
            sp[x, y] = (r, g, b, 255)
    return sc

def robot(pose):
    fig = Image.new('RGBA', (N, N))
    top = {'idle': 15, 'run1': 15, 'run2': 14, 'jump': 11, 'crouch': 30, 'stop': 15}[pose]
    h = 26 if pose == 'crouch' else 32
    bot = top + h
    legs = {'idle': [((25,46),(25,59)), ((38,46),(38,59))], 'stop': [((25,46),(22,59)), ((38,46),(41,59))],
            'run1': [((24,45),(16,55)), ((39,45),(44,59))], 'run2': [((30,45),(30,59)), ((36,45),(44,52))],
            'jump': [((25,42),(21,52)), ((38,42),(42,49))], 'crouch': [((24,55),(22,59)), ((39,55),(41,59))]}[pose]
    lg = Layer()
    for (x0, y0), (x1, y1) in legs: lg.line([(x0, y0), (x1, y1)], METD, 3)
    put(fig, lg)
    ft = Layer()
    for _, (x, y) in legs: ft.rect(x-4, y-2, x+4, y+1, ORG); ft.rect(x-4, y, x+4, y+1, ORGD)
    put(fig, ft)
    mid = top + h//2
    ends = {'idle': [(7, mid+13), (56, mid+13)], 'stop': [(8, mid+12), (58, mid-6)], 'run1': [(5, mid+10), (57, mid-3)],
            'run2': [(8, mid-3), (56, mid+11)], 'jump': [(5, mid-19), (58, mid-19)], 'crouch': [(7, bot-1), (56, bot-1)]}[pose]
    ar = Layer()
    for (hx, hy), sx in zip(ends, (13, 50)): ar.line([(sx, mid), ((sx+hx)//2, (mid+hy)//2 + 2), (hx, hy)], MET, 3)
    put(fig, ar)
    b = Layer()
    b.d.rounded_rectangle((12, top, 51, bot), 6, fill=BODY)
    b.line([(18, top+1), (45, top+1)], LIGHT, 2); b.rect(49, top+6, 51, bot-6, SHADE); b.line([(17, bot-2), (46, bot-2)], SHADE, 3)
    b.line([(18, bot), (45, bot)], DEEP)
    b.d.rounded_rectangle((SX0-2, top+3, SX1+2, top+3+SH+3), 4, fill=DEEP)    # recessed bezel
    b.d.rounded_rectangle((SX0-1, top+4, SX1+1, top+4+SH+1), 3, fill=BEZEL)
    if h > 28:
        for x in range(20, 33, 3): b.line([(x, bot-5), (x, bot-3)], DEEP)        # speaker slots
        b.ell(40, bot-6, 43, bot-3, ORG); b.px([(46, bot-5), (46, bot-4)], RED)  # tuning dial and lamp
    put(fig, b)
    sc = screen(pose, top)
    if pose == 'crouch': sc = sc.crop((0, 0, SW, SH-1))
    fig.alpha_composite(sc, (SX0, top+5))
    ear = Layer(); ear.rect(9, mid-5, 12, mid+4, ORG); ear.rect(9, mid+2, 12, mid+4, ORGD); put(fig, ear)
    hd = Layer()
    for i, (hx, hy) in enumerate(ends):
        if pose == 'stop' and i == 1: hd.d.rounded_rectangle((hx-4, hy-9, hx+4, hy+4), 2, fill=ORG); hd.rect(hx-1, hy-6, hx+1, hy+1, RED)
        else: hd.ell(hx-3, hy-3, hx+3, hy+4, ORG); hd.line([(hx-2, hy+3), (hx+2, hy+3)], ORGD)
    put(fig, hd)
    lean = {'idle': 0, 'run1': -5, 'run2': -3, 'jump': 0, 'crouch': 8, 'stop': 2}[pose]
    an = Layer(); an.line([(32, top-1), (32+lean//2, top-4), (32+lean, top-7)], MET, 2); put(fig, an)
    tip = Layer(); tip.ell(29+lean, top-11, 35+lean, top-5, RED); tip.px([(31+lean, top-9)], C('ffd0d0')); put(fig, tip)
    return fig

def save_r(pose):
    fig = robot(pose); art = Artwork.new(N, N); px = fig.load()
    for y in range(N):
        for x in range(N):
            if px[x, y][3]: art.paint(x, y, px[x, y])
    art.save('robo_%s.json' % pose); art.export_png('robo_%s.png' % pose)
    return Image.open('robo_%s.png' % pose).convert('RGBA')

sheet = Image.new('RGBA', (1200, 860), C('222845'))
d = ImageDraw.Draw(sheet)
for i, (p, label) in enumerate(poses):
    x, y = 8 + (i % 3)*400, 10 + (i//3)*425
    sheet.alpha_composite(save_r(p).resize((384, 384), Image.NEAREST), (x, y))
    d.text((x+192, y+405), label, font=font, fill=C('ffffff'), anchor='mm')
sheet.save('robo_sheet.png')

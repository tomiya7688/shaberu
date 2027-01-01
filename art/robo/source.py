from girl_side import *   # noqa
from girl import N, LINE   # Layer, put, C, N, LINE, Artwork, Image, ImageDraw, ImageFont
BODY, LIGHT, SHADE, DEEP = C('46b7d6'), C('a6ecf7'), C('2f86a8'), C('23607e')
BEZEL, SCR, SCR2 = C('141a2c'), C('0d2a2a'), C('123836')
EYEC, EYEH, AMB, AMBD = C('8dffc4'), C('e6fff2'), C('ffc54d'), C('b9791f')
ORG, ORGD, RED, MET, METD = C('ff9f43'), C('c96f22'), C('ff5b5b'), C('aab3c8'), C('56607a')
SX0, SX1, SW, SH = 26, 49, 24, 20

def screen(pose, top):
    """The picture on the tube: eyes are lit shapes, the mouth is a sound waveform; then scanlines and glass."""
    sc = Image.new('RGBA', (SW, SH), SCR); d = ImageDraw.Draw(sc)
    d.ellipse((1, 1, SW-2, SH-2), fill=SCR2)  # the tube is brighter in the middle
    lit = Image.new('RGBA', (SW, SH)); l = ImageDraw.Draw(lit)
    for x in (6, 16):
        if pose == 'jump': l.line([(x, 8), (x+2, 5), (x+5, 8)], EYEC, 2)
        elif pose == 'crouch': l.line([(x, 7), (x+5, 7)], EYEC, 1)
        else:
            h = (3, 11) if pose == 'stop' else (4, 10)
            l.rounded_rectangle((x, h[0], x+4, h[1]), 2, fill=EYEC); l.point((x+3, h[0]+1), fill=EYEH)
    wave = {'idle': [0,0,-1,1,-2,2,-1,1,0,0], 'run1': [0,-1,2,-2,1,-1,2,-2,1,0], 'run2': [0,1,-1,1,-2,2,-1,1,-1,0],
            'jump': [0,-2,3,-3,3,-3,3,-3,2,0], 'crouch': [0]*10, 'stop': [0]*10}[pose]
    base = 15
    pts = [(6 + i*15//9, base + v) for i, v in enumerate(wave)]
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
    mid = top + h//2
    legs = {'idle': [((27,46),(27,59)), ((39,46),(40,59))], 'stop': [((27,46),(24,59)), ((39,46),(43,59))],
            'run1': [((27,45),(17,55)), ((39,45),(46,59))], 'run2': [((31,45),(30,59)), ((37,45),(47,52))],
            'jump': [((27,42),(21,52)), ((39,42),(45,49))], 'crouch': [((26,55),(24,59)), ((40,55),(43,59))]}[pose]
    lg = Layer()
    for a, z in legs: lg.line([a, z], METD, 3)
    put(fig, lg)
    ft = Layer()
    for _, (x, y) in legs:  # long toes pointing the way it faces
        ft.rect(x-3, y-2, x+6, y+1, ORG); ft.rect(x-3, y, x+6, y+1, ORGD); ft.px([(x+6, y-2)], (0, 0, 0, 0))
    put(fig, ft)
    near, far = {'idle': ((16, mid+14), (58, mid+11)), 'stop': ((15, mid+13), (59, mid-7)), 'run1': ((7, mid+10), (59, mid-2)),
                 'run2': ((26, mid+14), (55, mid+12)), 'jump': ((8, mid-18), (59, mid-17)), 'crouch': ((14, bot-1), (57, bot-1))}[pose]
    def arm(shoulder, hand, palm=False):
        a = Layer(); sx, sy = shoulder; hx, hy = hand
        a.line([shoulder, ((sx+hx)//2, (sy+hy)//2 + 2), hand], MET, 3); put(fig, a)
        g = Layer()
        if palm: g.d.rounded_rectangle((hx-4, hy-9, hx+3, hy+4), 2, fill=ORG); g.rect(hx-2, hy-6, hx, hy+1, RED)
        else: g.ell(hx-3, hy-3, hx+3, hy+4, ORG); g.line([(hx-2, hy+3), (hx+2, hy+3)], ORGD)
        put(fig, g)
    arm((50, mid), far, pose == 'stop')                      # far arm, behind the box
    side = Layer()                                           # the left side of the box, seen because it faces right
    side.poly([(11, top+5), (23, top), (23, bot), (11, bot-4)], SHADE)
    side.line([(13, top+5), (22, top+1)], BODY, 2)
    for y in (bot-10, bot-8, bot-6): side.line([(13, y), (19, y+1)], DEEP)   # vents
    put(fig, side)
    b = Layer()
    b.d.rounded_rectangle((22, top, 53, bot), 5, fill=BODY)
    b.line([(27, top+1), (48, top+1)], LIGHT, 2); b.line([(26, bot-2), (49, bot-2)], SHADE, 3); b.line([(27, bot), (48, bot)], DEEP)
    b.d.rounded_rectangle((SX0-2, top+3, SX1+2, top+3+SH+3), 4, fill=DEEP)
    b.d.rounded_rectangle((SX0-1, top+4, SX1+1, top+4+SH+1), 3, fill=BEZEL)
    if h > 28:
        for x in range(28, 39, 3): b.line([(x, bot-5), (x, bot-3)], DEEP)
        b.ell(44, bot-6, 47, bot-3, ORG); b.px([(50, bot-5), (50, bot-4)], RED)
    put(fig, b)
    sc = screen(pose, top)
    if pose == 'crouch': sc = sc.crop((0, 0, SW, SH-1))
    fig.alpha_composite(sc, (SX0, top+5))
    ear = Layer(); ear.ell(13, mid-7, 20, mid+1, ORG); ear.ell(15, mid-5, 18, mid-2, ORGD); put(fig, ear)
    arm((18, mid+3), near)                                   # near arm, in front of the side face
    lean = {'idle': -3, 'run1': -9, 'run2': -7, 'jump': -3, 'crouch': -10, 'stop': 1}[pose]
    an = Layer(); an.line([(30, top-1), (30+lean//2, top-4), (30+lean, top-7)], MET, 2); put(fig, an)
    tip = Layer(); tip.ell(27+lean, top-11, 33+lean, top-5, RED); tip.px([(29+lean, top-9)], C('ffd0d0')); put(fig, tip)
    return fig

font = ImageFont.truetype('/home/user/voice-game/fonts/NotoSansJP-Variable.ttf', 26)
poses = [('idle','立つ'),('run1','走る1'),('run2','走る2'),('jump','跳ぶ'),('crouch','しゃがむ'),('stop','止まる')]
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
two = Image.new('RGBA', (1040, 520), C('222845'))
one = save_r('idle')
two.alpha_composite(one.resize((512, 512), Image.NEAREST), (4, 4))
two.alpha_composite(one.transpose(Image.FLIP_LEFT_RIGHT).resize((512, 512), Image.NEAREST), (524, 4))
two.save('robo_side.png')

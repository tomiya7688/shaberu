import sys
sys.path.insert(0, '/home/user/tomiya7688/dot_editor/src')
from dot_editor_api import Artwork
from PIL import Image, ImageDraw, ImageFont
N = 64
def C(h): return tuple(int(h[i:i+2], 16) for i in (0, 2, 4)) + (255,)
LINE = C('3a2a4a')
HAIR, HAIRL, HAIRD = C('c3bdf0'), C('e8e4ff'), C('938bcf')
SKIN, SKIND, BLUSH = C('ffe6da'), C('f2bfb2'), C('ffaab0')
HAT, HATL = C('24202c'), C('4a4458')
DRESS, DRESSL, DRESSD = C('34303f'), C('514b60'), C('221f2b')
WHITE, WHITED, NAVY, GOLD = C('fbf8ff'), C('d5cde6'), C('27315c'), C('f0c34e')
EYE, EYEM, EYEL, MOUTH, TONGUE = C('4a2a72'), C('8a5cc4'), C('c9a6f2'), C('8c2f45'), C('ff7d86')

PAL = {'k': C('3a1f3f'), 'r': C('8a3a48'), 'W': C('ffffff'), 's': C('ded6ee'), 'd': C('4d2a8c'), 'm': C('8257c6'), 'g': C('bdaee0'), 'p': C('e9c9f6'), 'h': C('ffffff')}
EYE_ART = ['.kkkkkk.',
           'rWddddWk',
           '.WhhddW.',
           '.WdggmW.',
           '..pppp..']

class Layer:
    """One part: drawn on its own, then outlined onto the figure so parts stay readable."""
    def __init__(s): s.im = Image.new('RGBA', (N, N)); s.d = ImageDraw.Draw(s.im)
    def poly(s, pts, c): s.d.polygon(pts, fill=c)
    def ell(s, x0, y0, x1, y1, c): s.d.ellipse((x0, y0, x1, y1), fill=c)
    def rect(s, x0, y0, x1, y1, c): s.d.rectangle((x0, y0, x1, y1), fill=c)
    def line(s, pts, c, w=1): s.d.line(pts, fill=c, width=w)
    def px(s, pts, c):
        for p in pts: s.d.point(p, fill=c)

def put(fig, layer, outline=LINE):
    a = layer.im.getchannel('A').load()
    f = fig.load()
    for y in range(N):
        for x in range(N):
            if not a[x, y] and any(0 <= x+dx < N and 0 <= y+dy < N and a[x+dx, y+dy] for dx, dy in ((1,0),(-1,0),(0,1),(0,-1))):
                f[x, y] = outline
    fig.alpha_composite(layer.im)

def girl(pose):
    fig = Image.new('RGBA', (N, N))
    dy = {'idle': 0, 'run1': 0, 'run2': -1, 'jump': -3, 'crouch': 14, 'stop': 0}[pose]
    flow = {'idle': 0, 'run1': -3, 'run2': -2, 'jump': -2, 'crouch': 0, 'stop': 1}[pose]  # hair trails when moving
    lift = 5 if pose == 'jump' else 0
    crouch = pose == 'crouch'
    def P(pts, ox=0, oy=dy): return [(x+ox, y+oy) for x, y in pts]
    def bottom(y): return min(y, 61)

    # back hair: one big wavy mass from the head to below the waist, wider toward the ends
    def W(pts):  # the lower the point, the further it trails when moving
        return [(x + round(flow * max(0, y-24) / 24), bottom(y + dy)) for x, y in pts]
    b = Layer()
    right = [(44,14),(48,19),(49,25),(48,29),(51,33),(53,37),(51,41),(53,45),(56,48),(55,51),(51,52),(48,50),(46,53),(43,50),(40,46)]
    left = [(63-x, y) for x, y in right]
    b.poly(W(left[::-1] + right), HAIR)
    put(fig, b)
    st = Layer()
    for strand in ([(15,27),(14,31),(12,35),(12,39),(14,43),(13,47),(11,49)], [(20,36),(19,40),(20,44),(18,48)]):
        st.line(W(strand), HAIRD); st.line(W([(63-x, y) for x, y in strand]), HAIRD)
    st.line(W([(14,34),(14,39)]), HAIRL, 2); st.line(W([(49,34),(49,39)]), HAIRL, 2)
    fig.alpha_composite(st.im)

    # legs
    l = Layer()
    if crouch:
        legs = [((27,57),(23,60)), ((35,57),(40,60))]
    elif pose == 'run1':
        legs = [((28,50),(21,57)), ((35,50),(40,59))]
    elif pose == 'run2':
        legs = [((30,50),(30,59)), ((34,50),(41,54))]
    elif pose == 'jump':
        legs = [((28,47),(24,53)), ((35,47),(39,51))]
    else:
        legs = [((28,50),(28,59)), ((35,50),(35,59))]
    for (x0, y0), (x1, y1) in legs:
        l.line([(x0, y0), (x1, y1)], SKIN, 3)
    put(fig, l)
    sh = Layer()
    for _, (x1, y1) in legs:
        sh.rect(x1-2, y1-1, x1+2, y1+1, DRESSD); sh.px([(x1-1, y1-1)], HATL); sh.rect(x1-1, y1-3, x1+1, y1-2, WHITE)
    put(fig, sh)

    # skirt with white frill
    s = Layer()
    hem = 60 if crouch else 52 - lift
    waist = 50 if crouch else 42
    flare = 2 if pose in ('jump', 'run1', 'run2') else 0
    s.poly([(25, waist), (38, waist), (45+flare, hem-2), (18-flare, hem-2)], DRESS)
    for x in range(18-flare, 46+flare, 4):
        s.ell(x, hem-3, x+3, hem, WHITE)
    s.line([(19-flare, hem-4), (44+flare, hem-4)], DRESSL)
    s.line([(28, waist+2), (26, hem-5)], DRESSD); s.line([(36, waist+2), (39, hem-5)], DRESSD)
    put(fig, s)

    # torso: white blouse, black jumper dress, navy ribbon
    t = Layer()
    top = 47 if crouch else 33 + dy
    t.poly([(25, top), (38, top), (39, waist), (24, waist)], WHITE)
    t.poly([(24, top+4), (28, top+2), (29, top+5), (34, top+5), (35, top+2), (39, top+4), (39, waist), (24, waist)], DRESS)
    t.line([(25, waist-1), (38, waist-1)], DRESSL)
    t.px([(31, top+7), (31, top+9)], GOLD)
    put(fig, t)


    # face
    nk = Layer()
    nk.rect(29, 32+dy, 34, 36+dy, SKIND)  # neck, in the shadow of the chin
    fig.alpha_composite(nk.im)
    f = Layer()
    # round cheeks narrowing to a small chin, as in the illustration
    f.poly(P([(19,13),(44,13),(44,27),(19,27)]), SKIN)
    fig.alpha_composite(f.im)

    # front hair: bangs, side locks and the two small tails
    fr = Layer()
    fr.poly(P([(17,24),(17,15),(23,9),(33,8),(42,11),(46,17),(46,25),(43,21),(41,24),(39,18),(36,22),(34,17),(30,23),(28,17),(24,22),(23,18),(20,25)]), HAIR)
    put(fig, fr)
    sl = Layer()
    lock = [(17,19),(21,21),(20,27),(21,31),(22,35),(20,39),(17,40),(19,37),(18,33),(16,28)]
    sl.poly([(x, bottom(y+dy)) for x, y in lock], HAIR)
    sl.poly([(x, bottom(y+dy)) for x, y in [(63-x, y) for x, y in lock]], HAIR)
    put(fig, sl, HAIRD)
    tw = Layer()
    tail = [(18,16),(13,17),(10,20),(9,24),(10,28),(8,32),(6,33),(9,35),(13,33),(15,29),(14,24),(16,21)]
    tw.poly(P([(x + (flow if y > 20 else 0), y) for x, y in tail]), HAIR)
    tw.poly(P([(63-x + (flow if y > 20 else 0), y) for x, y in tail]), HAIR)
    put(fig, tw, HAIRD)
    # arms: puffy white sleeves with small hands
    a = Layer(); hands = []
    sy = top + 2
    ends = {'idle': [(19, sy+9), (44, sy+9)], 'run1': [(17, sy+5), (45, sy+8)], 'run2': [(20, sy+10), (45, sy+2)],
            'jump': [(15, sy-7), (49, sy-7)], 'crouch': [(20, sy+8), (43, sy+8)], 'stop': [(20, sy+9), (50, sy-1)]}[pose]
    for (hx, hy), sx in zip(ends, (25, 38)):
        a.line([(sx, sy), ((sx+hx)//2, (sy+hy)//2), (hx, hy)], WHITE, 4)
        a.ell(sx-2, sy-2, sx+2, sy+2, WHITE)
        hands.append((hx, hy))
    put(fig, a, C('8d7fae'))
    h = Layer()
    for x, y in hands:
        h.ell(x-2, y-1, x+1, y+2, SKIN)
    if pose == 'stop':
        hx, hy = hands[1]; h.rect(hx-1, hy-4, hx+3, hy+2, SKIN); h.px([(hx, hy-4), (hx+2, hy-4)], SKIND)
    put(fig, h)

    # chin, drawn after the sleeves so nothing cuts it off: rounded cheeks into a small point
    jaw = {21: 28, 22: 29, 23: 30, 24: 31, 25: 31, 26: 32, 27: 32, 28: 33, 29: 33, 30: 34, 31: 34}
    ch = Layer()
    ch.rect(19, 28+dy, 44, 34+dy, HAIR)                          # hair behind the chin, wipes stray lines
    for x in range(29, 35):
        ch.line([(x, 33+dy), (x, 35+dy)], SKIND)                 # neck in shadow
    for lx, jy in jaw.items():
        for x in (lx, 63-lx):
            ch.line([(x, 27+dy), (x, jy+dy-1)], SKIN)
            if x in (21, 42): ch.px([(x, 27+dy)], C('e4a597'))
            ch.px([(x, jy+dy)], C('e4a597'))                      # jaw line
    fig.alpha_composite(ch.im)
    half = ['....owwww...',
            '...owwwwwwo.',
            '..owwwwwwwwo',
            '..owwwwnnwwg',
            '..oswswnnnng',
            '..okssswnnwn',
            '..okkkkwnwww',
            '..okkkkkwwwk',
            '..okkkkkkkkk']
    col = {'o': C('6f5f96'), 'w': WHITE, 's': WHITED, 'n': NAVY, 'g': GOLD, 'k': DRESS}
    up = Layer()
    rows = half[:3] if crouch else half
    y0 = 49 if crouch else 35 + dy
    for j, row in enumerate(rows):
        for i, ch in enumerate(row + row[::-1]):
            if ch != '.': up.px([(20 + i, y0 + j)], col[ch])
    fig.alpha_composite(up.im)
    if not crouch:
        strap = Layer()
        strap.line([(26, y0 + 6), (41, y0 + 9)], C('6b5a7a'))  # bag strap, below the bow
        fig.alpha_composite(strap.im)

    if pose == 'jump':
        up_arm = Layer()
        for (hx, hy), sx in zip(hands, (24, 39)):
            up_arm.line([(sx, y0 + 2), (hx, hy + 2)], WHITE, 4)
        put(fig, up_arm, C('6f5f96'))
        hh = Layer()
        for hx, hy in hands:
            hh.ell(hx-2, hy-2, hx+2, hy+2, SKIN)
        put(fig, hh)

    # shoulder bag and the white cat
    bg = Layer()
    by = min(waist + 1, 50)
    bg.rect(40, by, 49, by+6, HATL); bg.line([(40, by+3), (49, by+3)], HAT); bg.px([(45, by+4)], GOLD)
    put(fig, bg)
    cat = Layer()
    cat.ell(41, by-5, 48, by, WHITE); cat.poly([(41, by-3), (41, by-7), (44, by-4)], WHITE); cat.poly([(45, by-4), (48, by-7), (48, by-3)], WHITE)
    cat.px([(43, by-3), (46, by-3)], LINE); cat.px([(44, by-1), (45, by-1)], BLUSH)
    put(fig, cat)

    hl = Layer()
    hl.line(P([(22,14),(27,11),(34,11)]), HAIRL, 2); hl.line(P([(38,12),(42,15)]), HAIRL)
    for x0, x1 in ((25,23), (32,31), (38,39)):
        hl.line(P([(x0,13),(x1,18)]), HAIRD)
    hl.line(P([(19,28),(20,33)]), HAIRL); hl.line(P([(45,28),(45,32)]), HAIRL)
    fig.alpha_composite(hl.im)

    e = Layer()
    for x in (25, 36):
        cx = 23 if x == 25 else 35
        if crouch:
            e.line(P([(cx,25),(cx+2,26),(cx+5,25)]), EYE)
        elif pose == 'jump':
            e.line(P([(cx,26),(cx+2,23),(cx+5,26)]), EYE)
        else:
            for j, row in enumerate(EYE_ART):
                for i, ch in enumerate(row):
                    # the right eye mirrors the lids and lashes; the highlight stays on the upper left
                    if x == 36 and (ch in 'kr' or row[7-i] in 'kr' or ch == '.'): ch = row[7-i]
                    if ch != '.': e.px([((22 if x == 25 else 34) + i, 23+dy+j)], PAL[ch])
    e.line(P([(24,29),(26,29)]), BLUSH); e.line(P([(37,29),(39,29)]), BLUSH)
    if pose in ('stop', 'crouch'):
        e.line(P([(31,31),(32,31)]), MOUTH)
    else:
        e.line(P([(30,30),(33,30)]), C('b0455c')); e.line(P([(31,31),(32,31)]), TONGUE)
    fig.alpha_composite(e.im)
    # beret, ribbons, hairpins
    ht = Layer()
    ht.ell(12, 3+dy, 44, 16+dy, HAT); ht.ell(10, 7+dy, 25, 20+dy, HAT)
    put(fig, ht)
    fr2 = Layer()
    fr2.poly(P([(20,14),(26,10),(36,9),(43,13),(44,17),(36,14),(28,15),(23,18),(19,20)]), HAIR)
    fig.alpha_composite(fr2.im)
    d = Layer()
    d.line(P([(18,7),(26,5),(34,5)]), HATL, 2)
    d.poly(P([(47,15),(52,12),(52,18)]), HAT); d.poly(P([(47,15),(43,12),(44,18)]), HAT); d.line(P([(48,17),(50,23)]), HAT)
    d.poly(P([(14,19),(10,17),(11,22)]), HAT); d.line(P([(13,20),(12,26)]), HAT)
    d.line(P([(40,15),(43,12)]), GOLD); d.line(P([(41,17),(44,14)]), GOLD)
    d.line(P([(20,21),(23,19)]), HAT); d.line(P([(20,19),(23,21)]), HAT)
    fig.alpha_composite(d.im)
    return fig

def save(pose):
    fig = girl(pose)
    art = Artwork.new(N, N)
    px = fig.load()
    for y in range(N):
        for x in range(N):
            if px[x, y][3]: art.paint(x, y, px[x, y])
    art.save('girl_%s.json' % pose); art.export_png('girl_%s.png' % pose)
    return Image.open('girl_%s.png' % pose).convert('RGBA')

poses = [('idle','立つ'),('run1','走る1'),('run2','走る2'),('jump','跳ぶ'),('crouch','しゃがむ'),('stop','止まる')]
font = ImageFont.truetype('/home/user/voice-game/fonts/NotoSansJP-Variable.ttf', 26)
if __name__ == '__main__':
    sheet = Image.new('RGBA', (1200, 860), C('565c86'))
    d = ImageDraw.Draw(sheet)
    for i, (p, label) in enumerate(poses):
        x, y = 8 + (i % 3)*400, 10 + (i//3)*425
        sheet.alpha_composite(save(p).resize((384, 384), Image.NEAREST), (x, y))
        d.text((x+192, y+405), label, font=font, fill=C('ffffff'), anchor='mm')
    sheet.save('girl_sheet.png')

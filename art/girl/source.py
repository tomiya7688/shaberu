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

    # back hair: long and wavy
    b = Layer()
    b.poly([(x, bottom(y+dy)) for x, y in [(17,14),(45,14),(50,24),(49,32),(53,38),(49,43),(52,48),(45,47),(40,40),(22,40),(17,49),(10+flow,50),(13+flow,43),(8+flow,40),(13,33),(11,25)]], HAIR)
    for x0 in (15, 47):
        b.line([(x0, bottom(30+dy)), (x0-2+flow//2, bottom(36+dy)), (x0+1+flow, bottom(42+dy)), (x0-1+flow, bottom(47+dy))], HAIRD)
    put(fig, b)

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

    rb = Layer()
    rb.poly(P([(31,34),(26,32),(27,37)], 0, top-33), NAVY); rb.poly(P([(32,34),(37,32),(36,37)], 0, top-33), NAVY)
    rb.line(P([(31,35),(29,40)], 0, top-33), NAVY); rb.line(P([(32,35),(34,40)], 0, top-33), NAVY)
    rb.rect(31, top, 32, top+2, GOLD)
    put(fig, rb)

    # face
    f = Layer()
    f.ell(18, 11+dy, 45, 34+dy, SKIN)
    put(fig, f)
    e = Layer()
    for x in (25, 36):
        if crouch:
            e.line(P([(x,25),(x+2,26),(x+5,25)]), EYE)
        elif pose == 'jump':
            e.line(P([(x,26),(x+2,23),(x+5,26)]), EYE)
        else:
            e.rect(x, 22+dy, x+5, 28+dy, EYE); e.rect(x+1, 25+dy, x+4, 27+dy, EYEM); e.rect(x+2, 27+dy, x+3, 28+dy, EYEL)
            e.rect(x+1, 23+dy, x+2, 24+dy, WHITE); e.px(P([(x+4,26)]), WHITE); e.line(P([(x-1,21),(x+5,21)]), LINE)
    e.line(P([(23,29),(25,29)]), BLUSH); e.line(P([(41,29),(43,29)]), BLUSH)
    if pose in ('stop', 'crouch'):
        e.line(P([(32,31),(35,31)]), MOUTH)
    else:
        e.poly(P([(31,29),(37,29),(35,32),(33,32)]), MOUTH); e.line(P([(33,32),(35,32)]), TONGUE)
    fig.alpha_composite(e.im)

    # front hair: bangs, side locks and the two small tails
    fr = Layer()
    fr.poly(P([(17,24),(17,15),(23,9),(33,8),(42,11),(46,17),(46,25),(43,21),(41,24),(39,18),(36,22),(34,17),(30,23),(28,17),(24,22),(23,18),(20,25)]), HAIR)
    fr.poly([(x, bottom(y+dy)) for x, y in [(17,18),(21,20),(20,31),(20,36),(17,39),(18,43),(13+flow,41),(15,36),(14,30)]], HAIR)
    fr.poly([(x, bottom(y+dy)) for x, y in [(46,18),(43,22),(45,30),(45,33),(48,35),(47,38),(52+0,37),(49,33),(49,28)]], HAIR)
    fr.poly(P([(16,18),(9+flow,21),(7+flow,29),(11+flow,27),(10+flow,33),(15,27)]), HAIR)
    fr.poly(P([(47,17),(55+flow,19),(56+flow,27),(53+flow,25),(54+flow,31),(48,25)]), HAIR)
    put(fig, fr)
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

    # shoulder bag and the white cat
    bg = Layer()
    by = min(waist + 1, 50)
    bg.line([(27, top+1), (42, by+1)], DRESSD)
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
    hl.line(P([(18,30),(19,36)]), HAIRL); hl.line(P([(46,30),(45,34)]), HAIRL)
    fig.alpha_composite(hl.im)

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

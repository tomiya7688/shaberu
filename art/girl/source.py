"""The girl in a three-quarter view facing right (the game mirrors it for left)."""
import sys, math
sys.path.insert(0, '/home/user/tomiya7688/dot_editor/src')
from dot_editor_api import Artwork
from PIL import Image, ImageDraw, ImageFont
N = 64
def C(h): return tuple(int(h[i:i+2], 16) for i in (0, 2, 4)) + (255,)
LINE = C('3a2a4a')
HAIR, HAIRL, HAIRD = C('c3bdf0'), C('e8e4ff'), C('938bcf')
SKIN, SKIND, JAW, BLUSH = C('ffe6da'), C('f2bfb2'), C('e4a597'), C('ffd0c8')
HAT, HATL = C('24202c'), C('4a4458')
DRESS, DRESSL, DRESSD = C('34303f'), C('514b60'), C('221f2b')
WHITE, WHITED, NAVY, GOLD, EDGE = C('fbf8ff'), C('d5cde6'), C('27315c'), C('f0c34e'), C('6f5f96')
MOUTH, TONGUE = C('b0455c'), C('ff7d86')
PAL = {'k': C('3a1f3f'), 'r': C('8a3a48'), 'W': C('ffffff'), 'd': C('4d2a8c'), 'g': C('bdaee0'), 'p': C('e9c9f6'), 'h': C('ffffff'), 'm': C('8257c6')}
NEAR_EYE = ['.kkkkkk.',
            'rWddddWk',
            '.WhhddW.',
            '.WdggmW.',
            '..pppp..']
FAR_EYE = ['.kkkk.',      # the far eye is narrower because the head is turned
           'Wddddk',
           'WhhddW',
           'WdggmW',
           '.pppp.']

class Layer:
    def __init__(s): s.im = Image.new('RGBA', (N, N)); s.d = ImageDraw.Draw(s.im)
    def poly(s, pts, c): s.d.polygon(pts, fill=c)
    def ell(s, x0, y0, x1, y1, c): s.d.ellipse((x0, y0, x1, y1), fill=c)
    def rect(s, x0, y0, x1, y1, c): s.d.rectangle((x0, y0, x1, y1), fill=c)
    def line(s, pts, c, w=1): s.d.line(pts, fill=c, width=w)
    def px(s, pts, c):
        for p in pts: s.d.point(p, fill=c)

def put(fig, layer, outline=LINE):
    a = layer.im.getchannel('A').load(); f = fig.load()
    for y in range(N):
        for x in range(N):
            if not a[x, y] and any(0 <= x+i < N and 0 <= y+j < N and a[x+i, y+j] for i, j in ((1,0),(-1,0),(0,1),(0,-1))):
                f[x, y] = outline
    fig.alpha_composite(layer.im)

def girl(pose):
    fig = Image.new('RGBA', (N, N))
    dy = {'idle': 0, 'run1': 0, 'run2': -1, 'jump': -3, 'crouch': 14, 'stop': 0}[pose]
    flow = {'idle': 0, 'run1': -4, 'run2': -3, 'jump': -3, 'crouch': 0, 'stop': 1}[pose]
    crouch = pose == 'crouch'
    lift = 5 if pose == 'jump' else 0
    def P(pts): return [(x, min(y + dy, 61)) for x, y in pts]
    def W(pts): return [(x + round(flow * max(0, y-24) / 24), min(y + dy, 61)) for x, y in pts]

    # back hair: streams behind her (to the left), only a little shows in front
    b = Layer()
    b.poly(W([(22,13),(42,14),(45,22),(43,32),(39,40),(32,46),(26,47),(21,53),(17,49),(11,53),(5,51),(4,46),(8,43),(3,39),(8,34),(6,29),(11,24),(14,17)]), HAIR)
    put(fig, b)
    st = Layer()
    for strand in ([(15,28),(13,33),(14,37),(11,41),(12,45),(9,49)], [(21,36),(19,40),(20,44),(17,49)], [(27,38),(25,42),(26,45)]):
        st.line(W(strand), HAIRD)
    st.line(W([(16,33),(15,39)]), HAIRL, 2)
    fig.alpha_composite(st.im)

    # legs in profile, toes pointing right
    if crouch: legs = [((27,57),(25,60)), ((36,57),(40,60))]
    elif pose == 'run1': legs = [((29,50),(22,57)), ((36,50),(42,59))]
    elif pose == 'run2': legs = [((31,50),(30,59)), ((35,50),(43,54))]
    elif pose == 'jump': legs = [((29,47),(25,53)), ((36,47),(41,51))]
    else: legs = [((30,50),(30,59)), ((36,50),(37,59))]
    l = Layer()
    for a, z in legs: l.line([a, z], SKIN, 3)
    put(fig, l)
    sh = Layer()
    for _, (x, y) in legs:
        sh.rect(x-1, y-3, x+1, y-2, WHITE); sh.rect(x-2, y-1, x+3, y+1, DRESSD); sh.px([(x+1, y-1)], HATL)
    put(fig, sh)

    # skirt
    s = Layer()
    hem = 60 if crouch else 52 - lift
    waist = 50 if crouch else 42
    flare = 2 if pose in ('jump', 'run1', 'run2') else 0
    s.poly([(27, waist), (39, waist), (45+flare, hem-2), (19-2*flare, hem-2)], DRESS)
    for x in range(19-2*flare, 45+flare, 4): s.ell(x, hem-3, x+3, hem, WHITE)
    s.line([(20-2*flare, hem-4), (44+flare, hem-4)], DRESSL)
    s.line([(30, waist+2), (27, hem-5)], DRESSD); s.line([(38, waist+2), (40, hem-5)], DRESSD)
    put(fig, s)
    t = Layer()
    top = 47 if crouch else 33 + dy
    t.poly([(27, top), (38, top), (40, waist), (26, waist)], DRESS)
    put(fig, t)

    # far arm first (partly hidden by the body)
    sy = top + 2
    far, near = {'idle': ((43, sy+9), (23, sy+9)), 'run1': ((45, sy+6), (19, sy+7)), 'run2': ((41, sy+10), (26, sy+9)),
                 'jump': ((49, sy-7), (17, sy-6)), 'crouch': ((43, sy+8), (23, sy+8)), 'stop': ((50, sy-1), (23, sy+9))}[pose]
    def arm(shoulder, hand):
        a = Layer(); sx, y = shoulder
        a.line([shoulder, ((sx+hand[0])//2, (y+hand[1])//2), hand], WHITE, 4); put(fig, a, EDGE)
        h = Layer(); hx, hy = hand
        if pose == 'stop' and hx > 40: h.rect(hx-1, hy-4, hx+3, hy+2, SKIN); h.px([(hx, hy-4), (hx+2, hy-4)], SKIND)
        else: h.ell(hx-2, hy-1, hx+1, hy+2, SKIN)
        put(fig, h)
    if pose != 'jump': arm((38, sy), far)

    # face: back of the cheek on the left, the profile side and the chin pushed to the right
    f = Layer()
    f.poly(P([(24,14),(45,14),(46,23),(46,26),(47,28),(46,29),(46,31),(43,33),(39,34),(34,33),(28,31),(24,28)]), SKIN)
    put(fig, f, JAW)
    nk = Layer(); nk.rect(30, 34+dy, 34, min(35+dy, 61), SKIND); fig.alpha_composite(nk.im)

    # collar, bow and jumper, turned a little to the right
    if not crouch:
        rows = ['....oswwwwo.....', '..owwwwwwwwwo...', '.owwwwwnngwwwo..', '.oswsnnnngnnwo..', '.okssswnnwnswo..',
                '.okkkkwnwnwkko..', '.okkkkkwwwkkko..', '.okkkkkkkkkkko..']
        col = {'o': EDGE, 'w': WHITE, 's': WHITED, 'n': NAVY, 'g': GOLD, 'k': DRESS}
        u = Layer()
        for j, row in enumerate(rows):
            for i, ch in enumerate(row):
                if ch != '.': u.px([(25 + i, 35 + dy + j)], col[ch])
        fig.alpha_composite(u.im)
    else:
        u = Layer(); u.poly([(28, 49), (38, 49), (36, 52), (30, 52)], WHITE); u.rect(32, 50, 34, 51, NAVY); fig.alpha_composite(u.im)

    # shoulder bag with the cat, on the near hip toward the front
    by = min(waist + 5, 52)
    bg = Layer()
    bg.line([(28, top+6), (43, by+1)], C('6b5a7a'))
    bg.rect(42, by, 49, by+5, HATL); bg.line([(42, by+2), (49, by+2)], HAT); bg.px([(46, by+3)], GOLD)
    put(fig, bg)
    cat = Layer()
    cat.ell(43, by-4, 49, by, WHITE); cat.poly([(43, by-2), (43, by-6), (45, by-3)], WHITE); cat.poly([(47, by-3), (49, by-6), (49, by-2)], WHITE)
    cat.px([(45, by-2), (48, by-2)], LINE)
    put(fig, cat)
    arm((29, sy), near)
    if pose == 'jump': arm((38, sy), far)

    # bangs, swept toward the front
    fr = Layer()
    fr.poly(P([(19,24),(19,15),(25,9),(36,8),(44,11),(47,17),(46,25),(44,21),(43,23),(41,18),(38,22),(37,17),(33,23),(31,17),(27,22),(26,18),(23,25)]), HAIR)
    put(fig, fr, HAIRD)
    hl = Layer()
    hl.line(P([(25,13),(30,10),(38,11)]), HAIRL, 2)
    for x0, x1 in ((28,27), (35,34), (41,42)): hl.line(P([(x0,13),(x1,17)]), HAIRD)
    fig.alpha_composite(hl.im)

    # side hair IN FRONT of the face: a broad near lock over the cheek with its shadow, a thin far one
    near_lock = [(20,16),(29,17),(29,23),(27,27),(28,31),(31,35),(30,39),(27,42),(24,42),(26,38),(23,35),(20,30),(19,23)]
    far_lock = [(45,18),(46,23),(45,27),(46,30),(45,33),(47,31),(47,23)]
    shade = Layer(); shade.poly(P([(x+1, y+1) for x, y in near_lock]), JAW)
    mask = fig.load(); sp = shade.im.load()
    for y in range(N):
        for x in range(N):
            if sp[x, y][3] and mask[x, y] == SKIN: mask[x, y] = SKIND
    sl = Layer()
    sl.poly(P(near_lock), HAIR); sl.poly(P(far_lock), HAIR)
    put(fig, sl, HAIRD)
    sh2 = Layer(); sh2.line(P([(23,19),(22,27),(24,33),(28,37)]), HAIRL); fig.alpha_composite(sh2.im)
    tw = Layer()
    tw.poly(P([(19,16),(13,16),(9,19),(7+0,23),(8+flow//2,27),(5+flow,31),(3+flow,33),(7+flow,35),(12+flow//2,32),(14,28),(14,23),(18,21)]), HAIR)
    put(fig, tw, HAIRD)

    # eyes, blush, mouth: all shifted toward the side she faces
    e = Layer()
    if pose in ('crouch', 'jump'):
        tip = 26 if crouch else 23
        base = 25 if crouch else 26
        e.line(P([(30,base),(33,tip),(36,base)]), PAL['k']); e.line(P([(41,base),(43,tip),(45,base)]), PAL['k'])
    else:
        for art, ox in ((NEAR_EYE, 29), (FAR_EYE, 40)):
            for j, row in enumerate(art):
                for i, ch in enumerate(row):
                    if ch != '.': e.px([(ox + i, 23 + dy + j)], PAL[ch])
    e.line(P([(30,29),(32,29)]), BLUSH); e.line(P([(44,29),(45,29)]), BLUSH)
    e.px(P([(46,28)]), SKIND)  # nose
    if pose in ('stop', 'crouch'): e.line(P([(41,31),(42,31)]), MOUTH)
    else: e.line(P([(40,30),(43,30)]), MOUTH); e.line(P([(41,31),(42,31)]), TONGUE)
    fig.alpha_composite(e.im)

    # beret tilted back, ribbons, hairpins
    ht = Layer(); ht.ell(13, 3+dy, 43, 16+dy, HAT); ht.ell(9, 6+dy, 26, 20+dy, HAT); put(fig, ht)
    fr2 = Layer(); fr2.poly(P([(23,14),(29,10),(39,9),(45,13),(46,17),(38,14),(30,15),(25,18),(21,20)]), HAIR); fig.alpha_composite(fr2.im)
    d = Layer()
    d.line(P([(18,7),(26,5),(34,5)]), HATL, 2)
    d.poly(P([(15,19),(9,16),(10,22)]), HAT); d.poly(P([(15,19),(20,16),(19,22)]), HAT); d.line(P([(14,21),(11,27)]), HAT)
    pass
    d.line(P([(42,15),(45,12)]), GOLD); d.line(P([(43,17),(46,14)]), GOLD)
    fig.alpha_composite(d.im)
    return fig

def save(pose):
    fig = girl(pose); art = Artwork.new(N, N); px = fig.load()
    for y in range(N):
        for x in range(N):
            if px[x, y][3]: art.paint(x, y, px[x, y])
    art.save('girl_%s.json' % pose); art.export_png('girl_%s.png' % pose)
    return Image.open('girl_%s.png' % pose).convert('RGBA')

if __name__ == '__main__':
    poses = [('idle','立つ'),('run1','走る1'),('run2','走る2'),('jump','跳ぶ'),('crouch','しゃがむ'),('stop','止まる')]
    font = ImageFont.truetype('/home/user/voice-game/fonts/NotoSansJP-Variable.ttf', 26)
    sheet = Image.new('RGBA', (1200, 860), C('565c86')); d = ImageDraw.Draw(sheet)
    for i, (p, label) in enumerate(poses):
        x, y = 8 + (i % 3)*400, 10 + (i//3)*425
        sheet.alpha_composite(save(p).resize((384, 384), Image.NEAREST), (x, y))
        d.text((x+192, y+405), label, font=font, fill=C('ffffff'), anchor='mm')
    sheet.save('girl_sheet.png')
    big = Image.new('RGBA', (1040, 520), C('565c86'))
    for i, im in enumerate((save('idle'), save('idle').transpose(Image.FLIP_LEFT_RIGHT))):
        big.alpha_composite(im.resize((512, 512), Image.NEAREST), (4 + i*520, 4))
    big.save('side.png')

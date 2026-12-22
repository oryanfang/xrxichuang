# 六格窗的三版画面，每版六格都是同一个地方：a 窗外同一棵树，b 墙上同一个角落，c 同一块玻璃。输出 {a,b,c}{0..5}.jpg
import sys, os, math; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from concurrent.futures import ProcessPoolExecutor
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter as G, map_coordinates
W, H = 990, 708
Y, X = np.mgrid[0:H, 0:W].astype(float); V = Y / H; U = X / W
C = lambda *c: np.array(c, float)
def noise(seed, *oct, sx=1.):
    r = np.random.default_rng(seed); o = np.zeros((H, W))
    for s, k in oct:
        n = G(r.normal(size=(H, W)), (s, s * sx), mode='wrap'); o += k * n / n.std()
    return o
def mix(a, b, m): m = np.asarray(m)[..., None] if np.ndim(m) == 2 else m; return a * (1 - m) + b * m
def soft(c, s): return np.stack([G(c[..., i], s) for i in range(3)], -1)
def out(c, seed=1, grain=.010):
    c = np.clip(c, 0, None); c = np.where(c > .75, .75 + .25 * (1 - np.exp(-(c - .75) / .25)), c)
    return Image.fromarray((np.clip(c * (1 + G(np.random.default_rng(seed).normal(0, grain * 1.6, (H, W)), .7))[..., None], 0, 1) * 255).astype('uint8'))
def line(seed, base, *amp):
    r = np.random.default_rng(seed); y = np.full(W, float(base)); xs = np.arange(W)
    for f, a in amp:
        k = np.arange(-2 * f, W + 3 * f, f); n = r.normal(0, 1, len(k)); t = (xs + 2 * f) / f; i = t.astype(int); u = t - i; u = u * u * (3 - 2 * u)
        y += a * (n[i] * (1 - u) + n[i + 1] * u)
    return y
# ---------- a 窗外：远山、近坡、一棵树
FAR, MID = line(5, 318, (330, 34), (120, 11), (40, 3)), line(8, 392, (260, 26), (90, 9), (22, 2.2))
NEAR = 512 - 34 * np.sin(np.arange(W) / W * 2.5 + .25) + line(3, 0, (180, 5), (30, 1))
TX, TY = 655, int(NEAR[655])
def tree():
    r = np.random.default_rng(16); f = np.zeros((H, W))
    for _ in range(90):   # 树冠：许多小团叶子，外缘再用噪声咬碎
        a, q = r.uniform(0, 6.28), math.sqrt(r.uniform(0, 1)); x, y = TX + math.cos(a) * q * 92, TY - 150 + math.sin(a) * q * 66 - 10; s = r.uniform(20, 36)
        f = np.maximum(f, np.exp(-((X - x) ** 2 + ((Y - y) * 1.15) ** 2) / (2 * s * s)))
    m = np.clip((f - .40 + noise(4, (2.0, .05), (5, .06), (13, .07))) * 7, 0, 1)
    im = Image.new('L', (W, H), 0); d = ImageDraw.Draw(im); d.polygon([(TX - 9, TY + 5), (TX + 10, TY + 5), (TX + 5, TY - 110), (TX - 4, TY - 110)], fill=255)
    for a, l in ((-2.2, 88), (-1.0, 92), (-1.75, 110), (-1.35, 104)): d.line((TX, TY - 92, TX + math.cos(a) * l, TY - 92 + math.sin(a) * l), fill=255, width=5)
    return np.maximum(G(m, .8), G(np.asarray(im, float) / 255, .8)), f
def view(k):
    sky = {0: (C(.70, .77, .80), C(.97, .91, .80)), 1: (C(.42, .47, .58), C(.99, .74, .47)), 2: (C(.085, .115, .20), C(.21, .27, .40)),
           3: (C(.44, .49, .53), C(.60, .64, .65)), 4: (C(.66, .70, .76), C(.82, .84, .86)), 5: (C(.80, .81, .80), C(.86, .86, .84))}[k]
    c = mix(np.broadcast_to(sky[0], (H, W, 3)), sky[1], np.clip(V / .60, 0, 1) ** 1.25)
    cl = np.clip(noise(30, (18, .4), (46, 1.), sx=3.2) * .5, 0, 1) * np.clip(1 - V / .62, 0, 1)
    c = mix(c, {0: C(1., .97, .91), 1: C(1., .80, .62), 2: C(.25, .30, .42), 3: C(.37, .41, .45), 4: C(.9, .91, .93), 5: C(.88, .88, .87)}[k], cl * (.55, .55, .35, .6, .3, .1)[k])
    if k == 1: c += C(.75, .48, .22) * (np.exp(-(((X - 250) / 300) ** 2 + ((Y - 330) / 130) ** 2)))[..., None] * .55
    if k == 2:
        q = np.hypot(X - 262, Y - 128); c += C(.62, .70, .86) * (np.exp(-(q / 120) ** 2) * .20 + np.exp(-(q / 330) ** 2) * .16)[..., None]; c = mix(c, C(.95, .95, .92), G(np.clip((26 - q), 0, 1), 1.2))
    T, tf = tree(); tex = noise(12, (1.1, .5), (3, .6), (9, .7), sx=2.6); big = noise(13, (26, 1.), sx=3)
    far = {0: C(.60, .66, .68), 1: C(.47, .41, .44), 2: C(.12, .155, .245), 3: C(.44, .48, .50), 4: C(.68, .72, .77), 5: C(.80, .805, .795)}[k]
    mid = {0: C(.60, .62, .54), 1: C(.32, .285, .30), 2: C(.085, .115, .18), 3: C(.33, .37, .37), 4: C(.70, .73, .78), 5: C(.755, .76, .75)}[k]
    near = {0: C(.70, .64, .46), 1: C(.25, .205, .185), 2: C(.095, .125, .175), 3: C(.30, .325, .295), 4: C(.86, .88, .92), 5: C(.62, .63, .60)}[k]
    dk = {0: C(.265, .27, .19), 1: C(.145, .115, .11), 2: C(.035, .05, .085), 3: C(.17, .20, .18), 4: C(.35, .375, .41), 5: C(.52, .53, .515)}[k]
    haze = sky[1]
    for ln, col, s, hz in ((FAR, far, 2.2, .30), (MID, mid, 1.5, .18)):
        m = G(np.clip(Y - ln[None] + .5, 0, 1), s); d = np.clip((Y - ln[None]) / 130, 0, 1); c = mix(c, mix(col * (1 + .035 * big)[..., None], haze, d * hz + (.35 * d if k == 5 else 0)), m)
        if k == 1:   # 逆光：山脊上只剩一道亮边
            e = np.exp(-((Y - ln[None] - 1.5) / 2.0) ** 2) * (.35 + .65 * np.exp(-((X - 250) / 380) ** 2)); c += C(1.15, .74, .36) * (e * .80 + G(e, 7) * .55)[..., None]
    g = G(np.clip(Y - NEAR[None] + .5, 0, 1), .9); dist = np.clip((Y - NEAR[None]) / 200, 0, 1)
    gc = near * (1 + tex * (.016 + .034 * dist) * (1 if k != 4 else .4) + big * .022 - .16 * dist)[..., None]
    if k in (0, 2):   # 低低的光把树影拉得很长
        sx, sl, kk = ((1.55, .40, .60), (1.15, .46, .78))[k == 2]; hh = (Y - TY) / sl; src = [np.clip(TY - hh, 0, H - 1), np.clip(X - hh * sx, 0, W - 1)]
        s = map_coordinates(G(T, 1.6), src, order=1) * (hh > -2) * (hh < TY); s = G(s, 2.4) * .5 + G(s, 6) * .5 * np.clip(hh / 150, 0, 1) + G(s, 2.4) * .5 * (1 - np.clip(hh / 150, 0, 1))
        gc = mix(gc * (1.12 if k == 0 else 1.5), near * (C(.40, .43, .55) if k == 0 else C(.30, .32, .40)), np.clip(s * 1.1, 0, 1) * kk)
    c = mix(c, gc, g)
    if k == 1: e = np.exp(-((Y - NEAR[None] - 1.5) / 2.0) ** 2) * (.25 + .75 * np.exp(-((X - 300) / 420) ** 2)); c += C(1.1, .68, .32) * (e * .62 + G(e, 6) * .4)[..., None]
    gy, gx = np.gradient(G(tf, 5)); side = np.clip(-gx * 60 - gy * 40, -1, 1) if k != 2 else np.clip(-gx * 60 - gy * 50, -1, 1)
    tc = dk * (1 + .30 * noise(4, (2.2, .5), (6, .8)) * (k < 4))[..., None] + {0: C(.34, .32, .15), 1: C(.05, .03, .01), 2: C(.075, .095, .14), 3: C(.04, .045, .04), 4: C(.10, .10, .10), 5: C(.02, .02, .02)}[k] * np.clip(side, 0, 1)[..., None]
    if k == 4: tc = mix(tc, C(.90, .92, .95), np.clip(-gy * 95 + noise(4, (2.2, .5), (6, .8)) * .28 - .10, 0, .92))   # 雪落在朝上的一面
    if k == 1: e = np.clip(G(T, .6) - G(T, 3.0), 0, 1); tc += C(1.2, .74, .34) * (np.clip(e * 2.2, 0, 1) * np.clip((TX + 60 - X) / 150, .10, 1) * (T > .2))[..., None]
    c = mix(c, tc, T); c = soft(c, 1.1)   # 焦点略松，像隔着玻璃看
    g_ = c @ C(.3, .59, .11); c = mix(g_[..., None] * np.ones(3), c, .80)
    return c * (1.03 - .20 * ((U - .5) ** 2 + (V - .5) ** 2))[..., None]
def rainy(c, seed=12):
    r = np.random.default_rng(seed); bg = soft(c, 13); near = soft(c, 3); hh = np.zeros((H, W)); ds = []
    for n, a, b in ((8, 24, 40), (55, 8, 19), (480, 2, 6)): ds += [(r.uniform(0, W), r.uniform(0, H), r.uniform(a, b)) for _ in range(n)]
    for x, y0, n in ((300, -10, 28), (800, 90, 20)): ds += [(x + 8 * math.sin(k * .5) + r.normal(0, 3), y0 + k * 17 + r.normal(0, 4), r.uniform(3, 8)) for k in range(n)]
    used = []
    for x, y, q in sorted(ds, key=lambda d: -d[2]):
        if any(math.hypot(x - a, y - b) < (q + s) * .93 for a, b, s in used if s > 7): continue
        used.append((x, y, q)); y0, y1, x0, x1 = max(0, int(y - q * 2)), min(H, int(y + q * 2)), max(0, int(x - q * 2)), min(W, int(x + q * 2)); dx, dy = (X[y0:y1, x0:x1] - x) / q, (Y[y0:y1, x0:x1] - y) / q; a = r.uniform(0, 6.28)
        t = np.arctan2(dy, dx); rad = np.hypot(dx * (1 + .12 * np.clip(-dy, 0, 1)), dy / 1.12) * (1 + .06 * np.sin(t * 2 + a) + .035 * np.sin(t * 3 + a * 2)); hh[y0:y1, x0:x1] = np.maximum(hh[y0:y1, x0:x1], q * .62 * np.sqrt(np.clip(1 - rad ** 2, 0, 1)))
    hh = G(hh, 1.); gy, gx = np.gradient(hh); m = np.clip(hh / 1.6, 0, 1); sl = np.hypot(gx, gy)
    lens = np.stack([map_coordinates(near[..., i], [np.clip(Y + gy * 260, 0, H - 1), np.clip(X + gx * 260, 0, W - 1)], order=1) for i in range(3)], -1) * (1.22 - .60 * np.clip(sl / 1.5, 0, 1) ** 2)[..., None]
    sp = np.clip(1 - np.hypot(gx - .62, gy - .72) / .20, 0, 1) ** 2 * m
    return mix(bg * (1 - G(m, 5) * (1 - m) * .3)[..., None], lens, m) + sp[..., None] * C(.8, .82, .85)
def flakes(c, a0=1., seed=7, col=C(1., 1., 1.)):
    r = np.random.default_rng(seed)
    for n, lo, hi, a, s in ((150, 1.8, 3.6, .75, 1.1), (46, 4.5, 8, .55, 2.2), (12, 12, 20, .26, 4.5)):
        l = np.zeros((H, W))
        for _ in range(n): x, y, q = r.uniform(0, W), r.uniform(0, H), r.uniform(lo, hi); l = np.maximum(l, r.uniform(.55, 1) * (np.hypot(X - x, (Y - y) / 1.15) < q)) if q > 4 else spot(l, x, y, q, r.uniform(.55, 1))
        c = mix(c, col, np.clip(G(l, s) * a * a0, 0, 1))
    return c
def spot(l, x, y, q, v):
    y0, y1, x0, x1 = max(0, int(y - q - 2)), min(H, int(y + q + 2)), max(0, int(x - q - 2)), min(W, int(x + q + 2)); l[y0:y1, x0:x1] = np.maximum(l[y0:y1, x0:x1], v * (np.hypot(X[y0:y1, x0:x1] - x, Y[y0:y1, x0:x1] - y) < q)); return l
def a(k):
    c = view(k)
    if k == 3: return rainy(c)
    if k == 4: return flakes(c, .95)
    if k == 5:
        w = np.clip(.55 + .16 * noise(9, (55, .6), (120, 1.), sx=2.4) + .30 * np.exp(-((V - .66) / .17) ** 2) - .10 * V, 0, .90); return soft(mix(c, C(.875, .875, .86), w), 1.2)
    return c
# ---------- b 墙上同一个角落：光斜斜落下来，窗台上那枝玫瑰的影
def canvas(fn, s=2):
    im = Image.new('L', (W * s, H * s), 255); fn(ImageDraw.Draw(im)); return np.asarray(im.resize((W, H), Image.LANCZOS), float) / 255
SILL = 1290
def th_none(): return np.ones((H, W)), 0
def th_rose():
    from sill import rose, leaf
    def f(d):
        q_ = ((0, 62), (18, 76), (104, 76), (152, 42), (194, 33), (204, 43)); d.polygon([(1240 - q, SILL - y) for y, q in q_] + [(1240 + q, SILL - y) for y, q in reversed(q_)], fill=0)
        x, y, an = 1240, SILL - 190, -1.72
        for i in range(20):
            x2, y2 = x + math.cos(an) * 24, y + math.sin(an) * 24; d.line((x, y, x2, y2), fill=0, width=14); x, y, an = x2, y2, an + .014
            if i in (5, 10): q = 1 if i == 5 else -1; leaf(d, x + math.cos(an + q) * 30, y + math.sin(an + q) * 30, an + q * .95, 150, .58)
        rose(d, x, y, an + math.pi / 2, 2.05)
    return canvas(f), 0
def th_water():
    # 一杯水：杯壁挡一点光，水把光聚成一道亮弧
    cx, bot, top, rb, rt = 610, SILL / 2, SILL / 2 - 262, 62, 80; y = np.clip((bot - Y) / (bot - top), 0, 1); r = rb + (rt - rb) * y; q = (X - cx) / r; inn = (np.abs(q) < 1) * (Y < bot) * (Y > top); lvl = bot - 168
    wall = np.exp(-((np.abs(q) - .955) / .040) ** 2) * inn; base = np.exp(-((Y - bot + 9) / 9) ** 2) * inn; rim_ = np.exp(-((Y - top - 3) / 2.6) ** 2) * inn; water = inn * (Y > lvl); surf = np.exp(-((Y - lvl) / 2.6) ** 2) * inn
    m = 1 - np.clip(.10 * inn + .62 * wall + .55 * base + .42 * rim_ + .22 * water * (1 - np.clip(1 - np.abs(q) * 1.6, 0, 1)) + .40 * surf, 0, .82)
    v = (Y - lvl) / (bot - lvl); foc = np.exp(-((q + .10 * np.sin(v * 5)) / (.30 - .18 * np.clip(v, 0, 1))) ** 2) * water * np.clip(v * 1.6, 0, 1); arc = np.exp(-((np.hypot(q * 1.0, (v - 1.25) * 1.5) - .72) / .055) ** 2) * water * (v > .35)
    return m, .62 * foc + .55 * arc
def th_chair():
    # 椅背一角：弯弯的顶梁、几根细立柱
    def f(d):
        L, R_ = 930, 1500; top = 560
        d.line([(L + (R_ - L) * t, top - 62 * math.sin(math.pi * t) + 26) for t in np.linspace(0, 1, 60)], fill=0, width=46, joint='curve'); d.line([(L + 12 + (R_ - L - 24) * t, top + 330 - 16 * math.sin(math.pi * t)) for t in np.linspace(0, 1, 40)], fill=0, width=24, joint='curve')
        for x0, x1, w_ in ((L + 6, L + 46, 34), (R_ - 6, R_ - 46, 34)): d.line((x0, top + 20, x1, H * 2), fill=0, width=w_)
        for t in (.2, .35, .5, .65, .8): x = L + (R_ - L) * t; d.line((x, top - 40 * math.sin(math.pi * t) + 20, x + (.5 - t) * 60, top + 330), fill=0, width=13)
        d.polygon([(L - 10, top + 640), (R_ + 10, top + 640), (R_ + 40, top + 700), (L - 40, top + 700)], fill=0)
    return canvas(f), 0
def th_chime():
    # 风铃：一根绳，一只小铃，下面一片被风带起的纸
    def f(d):
        cx = 1230; d.line((cx, 0, cx, 330), fill=0, width=7)
        d.pieslice((cx - 118, 318, cx + 118, 318 + 250), 180, 360, fill=0); d.polygon([(cx - 118, 440), (cx + 118, 440), (cx + 128, 500), (cx - 128, 500)], fill=0); d.ellipse((cx - 18, 300, cx + 18, 336), fill=0)
        pts = [(cx + 2 + 60 * (t ** 2), 500 + 300 * t) for t in np.linspace(0, 1, 20)]; d.line(pts, fill=0, width=6); d.ellipse((cx - 16, 520, cx + 20, 556), fill=0)
        x, y, a_ = pts[-1][0], pts[-1][1], .30; c_, s_ = math.cos(a_), math.sin(a_); d.polygon([(x + px * c_ - py * -s_ * -1, y + px * s_ + py * c_) for px, py in ((-46, 0), (46, 0), (58, 330), (-34, 336))], fill=0)
    return canvas(f), 0
THINGS = {'none': th_none, 'rose': th_rose, 'water': th_water, 'chair': th_chair, 'chime': th_chime}
def b(k, thing='rose', close=None):
    R, K = THINGS[thing](); sill_y = SILL; s = 2
    mu = np.ones((H, W)); mu *= 1 - np.clip(9 - np.abs(X - 330), 0, 1); mu *= 1 - np.clip(8 - np.abs(Y - 150), 0, 1)
    edge = (Y < sill_y / s) * (X > 70) * (X < 860)
    def shadow(m, s1, s2):   # 离窗越远越虚
        a_, b_ = G(m, s1), G(m, s2); t = np.clip(.75 * (1 - V) + .25 * U, 0, 1); return a_ * (1 - t) + b_ * t
    sx, sy = X + (Y - 354) * .30, Y - (X - 495) * .16   # 斜着落
    warp = lambda m: map_coordinates(m, [np.clip(sy, 0, H - 1), np.clip(sx, 0, W - 1)], order=1)
    f = warp((edge * mu * R).astype(float)); pl = noise(3, (1.2, .5), (5, .5), (38, 1.)); wall, lit, s1, s2 = {0: (C(.56, .50, .44), C(.44, .36, .25), 3, 7), 1: (C(.33, .27, .245), C(.0, .0, .0), 3, 6), 2: (C(.115, .135, .195), C(.20, .245, .33), 4, 10),
        3: (C(.36, .39, .42), C(.20, .215, .225), 6, 11), 4: (C(.58, .60, .63), C(.26, .265, .27), 7, 15), 5: (C(.66, .65, .625), C(.17, .165, .15), 24, 38)}[k]
    L = shadow(f, s1, s2)
    if np.ndim(K): L = L + shadow(warp(K), s1 * .8, s2 * .8) * (0 if k == 1 else 1)
    if close is not None: L = close(L, sx, sy)
    if k == 3: L = L * (1 + .55 * (warp(np.clip(np.asarray(Image.fromarray((D8() * 127).astype('uint8')).resize((W, H)), float) / 127, 0, 2)) - 1))
    if k == 4:
        r = np.random.default_rng(5); l = np.zeros((H, W))
        for _ in range(120): l = spot(l, r.uniform(0, W), r.uniform(0, H), r.uniform(3, 8), r.uniform(.4, 1))
        L = L * (1 - .42 * (G(l, (4.5, 2.4)) * .6 + G(l, (9, 5)) * .8))
    c = wall * np.ones((H, W, 1)) * (1.04 - .14 * V)[..., None] + lit * L[..., None]
    if k == 1 and close is None:   # 太阳快走了，只剩窗边一线光
        q = warp(edge.astype(float)); rr = warp(R.astype(float)); gy, gx = np.gradient(G(q, 1.2)); e = np.clip(gx * 6, 0, 1) * np.clip(1.2 - .7 * V, 0, 1)
        c += C(1.0, .70, .41) * (G(e, 1.6) * .85 + G(e, 7) * .55 + G(e, 40) * 1.0)[..., None] + C(.17, .118, .068) * (shadow(q * rr, 3, 6) * np.clip(1.25 - 1.1 * U, .25, 1))[..., None]
    return c * (1 + pl * .012)[..., None]
def D8():
    from occluders import drops
    return drops(5)[300:1000, 100:1080]
# ---------- c 同一块玻璃：光、边、月色、雨、霜、雾气
def c_(k):
    pl = noise(6, (90, 1.), (200, .8))
    if k == 0:
        t = (X * .80 + Y * .60); m = np.zeros((H, W))
        for x, w_, v in ((560, 150, 1.), (770, 34, .7), (905, 100, .8)): m += v * np.clip((w_ - np.abs(t - x)) / 26, 0, 1)
        return mix(np.broadcast_to(C(.66, .57, .47), (H, W, 3)), C(.985, .92, .79), G(m, 9) * (.95 - .25 * V)) * (1 + pl * .02)[..., None]
    if k == 1:
        c = mix(np.broadcast_to(C(.40, .335, .30), (H, W, 3)), C(.27, .225, .21), V); t = X * .93 - Y * .36
        for x, w_, v in ((250, 3.2, 1.), (268, 1.6, .5), (610, 1.8, .28)): e = np.exp(-((t - x) / w_) ** 2); c = c + C(1.1, .74, .40) * ((e + G(e, 12) * 2.0) * v * (.5 + .5 * np.exp(-((V - .34) / .36) ** 2)))[..., None]
        return c + C(.10, .065, .03) * np.clip((250 - t) / 420, 0, 1)[..., None]
    if k == 2: q = np.hypot(X - 610, Y - 250); return mix(np.broadcast_to(C(.075, .10, .165), (H, W, 3)), C(.70, .75, .83), np.exp(-(q / 105) ** 2) * .85 + np.exp(-(q / 290) ** 2) * .24) * (1 + pl * .03 + noise(2, (1.6, .5), (4, .6)) * .022)[..., None]
    if k == 3: return rainy(view(3) * 1.02, 31)
    if k == 4:   # 霜：从边角往里薄下去的细晶
        e = np.minimum(np.minimum(X, W - X) / 330, (H - Y) / 330); n = noise(9, (3, .35), (11, .5), (34, .8)); f = np.clip(1.02 - e * 1.35 + n * .20, 0, 1) ** 1.5
        cr = np.abs(noise(10, (1.1, 1.), (2.6, .8))); bg = soft(view(4), 20) * C(.74, .80, .90)
        return mix(bg, C(.94, .965, 1.) * np.ones((H, W, 3)) * (.80 + .16 * np.clip(cr, 0, 2))[..., None], f * .90)
    n = noise(9, (8, .25), (40, .6), (110, 1.)); q = np.hypot((X - 560) / 330, (Y - 330) / 215); f = np.clip(.18 + .95 * np.clip(q + n * .10 - .35, 0, 1), 0, .94); f = G(f, 5)
    return mix(soft(view(0) * C(.80, .85, .86), 9), C(.895, .895, .88) * np.ones((H, W, 3)) * (1 + noise(3, (1.2, 1.)) * .012)[..., None], f)
def go(j):
    v, k = j; out({'a': a, 'b': b, 'c': c_}[v](k), k + 1).resize((550, 393), Image.LANCZOS).save(f'{sys.argv[1]}/{v}{k}.jpg', quality=91)
if __name__ == '__main__':
    with ProcessPoolExecutor(7) as e: list(e.map(go, [(v, k) for v in 'abc' for k in range(6)]))

# 四种风铃，和「光收走」「窗板」的几种收场。输出 {风铃}{0..5}.jpg、{样式}-{0,1,2}.jpg
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import six
from six import *
OUT = sys.argv[1]; CX = 612.
def rot(cx, cy, a): c, s = math.cos(a), math.sin(a); return (X - cx) * c + (Y - cy) * s, -(X - cx) * s + (Y - cy) * c
def seg(x0, y0, x1, y1, w_):   # 一条线段的遮挡
    dx, dy = x1 - x0, y1 - y0; t = np.clip(((X - x0) * dx + (Y - y0) * dy) / (dx * dx + dy * dy), 0, 1); return np.clip(w_ / 2 - np.hypot(X - x0 - t * dx, Y - y0 - t * dy) + .5, 0, 1)
def slip(x, y, a, w_, l, dens):   # 垂着的纸签：透一点光，末端略弯
    u, v = rot(x, y, a); u = u - 10 * np.clip(v / l, 0, 1) ** 2; m = np.clip(w_ / 2 - np.abs(u) + .5, 0, 1) * np.clip(v + .5, 0, 1) * np.clip(l - v + .5, 0, 1); return m * dens * (1 + .25 * (np.abs(np.abs(u) - w_ / 2 + 3) < 2.5))
def glass():
    # 玻璃风铃：薄薄一只圆泡，边深里浅，底下聚一弯光；长纸签被风带起一点
    cy, r = 232., 80.; q = np.hypot((X - CX) / r, (Y - cy) / (r * .93)); cut = Y < cy + r * .60; inn = (q < 1) * cut; edge = np.exp(-((q - .965) / .038) ** 2) * cut; lip = np.exp(-((Y - cy - r * .60) / 2.4) ** 2) * (np.abs(X - CX) < r * .78)
    o = .20 * inn + .74 * edge + .72 * lip; o += .40 * np.exp(-(((X - CX + 20) / 24) ** 2 + ((Y - cy + 2) / 15) ** 2)) * inn + .24 * np.exp(-(((X - CX - 26) / 15) ** 2 + ((Y - cy - 18) / 10) ** 2)) * inn   # 两笔淡淡的画
    o = np.maximum.reduce([o, seg(CX, -10, CX, cy - r * .93, 3) * .8, seg(CX, cy - 10, CX + 14, cy + 96, 2.6) * .7, np.clip(7 - np.hypot(X - CX - 4, Y - cy - 34), 0, 1) * .75, slip(CX + 14, cy + 94, -.13, 34, 178, .62)])
    k = np.exp(-((np.hypot((X - CX - 8) / 1.0, (Y - cy + 20) * 1.1) - 54) / 5) ** 2) * inn * (Y > cy + 4); return 1 - np.clip(o, 0, .85), .55 * k
def tubes():
    # 金属管风铃：一片圆木，六根细管长短不一，中间一只小木锤
    y0 = 176.; o = np.maximum(seg(CX, -10, CX, 96, 3), np.maximum(seg(CX, 96, CX - 62, y0, 2.2), seg(CX, 96, CX + 62, y0, 2.2))) * .75; d = np.clip(1.2 - np.hypot((X - CX) / 74, (Y - y0) / 11), 0, 1) * 6; o = np.maximum(o, np.clip(d, 0, .86)); hi = np.zeros((H, W))
    for i, (x, l, a) in enumerate(((-60, 196, .03), (-38, 236, .012), (-15, 270, -.01), (13, 252, -.02), (37, 214, -.035), (60, 176, -.05))):
        xx, yy = CX + x, y0 + 22; ex, ey = xx - math.sin(a) * l * -1, yy + math.cos(a) * l; o = np.maximum(o, seg(xx, y0, xx, yy, 1.8) * .6); o = np.maximum(o, seg(xx, yy, ex, ey, 11) * .80); hi += seg(xx + 7, yy + 6, ex + 7, ey - 4, 1.6)
    o = np.maximum(o, seg(CX, y0, CX + 6, y0 + 150, 1.8) * .55); o = np.maximum(o, np.clip(1.2 - np.hypot((X - CX - 6) / 26, (Y - y0 - 150) / 8), 0, 1) * .75); return 1 - np.clip(o, 0, .86), .16 * G(hi, .8)
def iron():
    # 铁铃：一口小钟，肩圆口阔，纸签细长
    cy, h_ = 170., 118.; v = (Y - cy) / h_; r = np.where(v < .28, 52 * np.sqrt(np.clip(1 - ((.28 - v) / .28) ** 2, 0, 1)), 52 + 20 * np.clip((v - .28) / .72, 0, 1) ** 1.7); o = np.clip(r - np.abs(X - CX) + .5, 0, 1) * (v > 0) * (v < 1) * .84
    o *= 1 - .16 * np.exp(-((v - .80) / .022) ** 2) - .16 * np.exp(-((v - .36) / .022) ** 2); ring = np.exp(-((np.hypot(X - CX, Y - cy + 13) - 12) / 2.6) ** 2) * .8
    o = np.maximum.reduce([o, ring, seg(CX, -10, CX, cy - 25, 3) * .8, seg(CX, cy + h_ - 6, CX + 12, cy + h_ + 66, 2.4) * .7, slip(CX + 12, cy + h_ + 64, -.17, 27, 196, .54)]); return 1 - o, 0
def shells():
    # 贝壳片：一根横木，几串薄片，透着光，各自转着角度
    r = np.random.default_rng(14); y0 = 118.; o = np.maximum.reduce([seg(CX, -10, CX - 92, y0, 2.4) * .7, seg(CX, -10, CX + 92, y0, 2.4) * .7, seg(CX - 112, y0 + 3, CX + 112, y0 - 3, 9) * .84]); k = np.zeros((H, W))
    for x, n in ((-92, 4), (-46, 6), (0, 7), (46, 5), (92, 4)):
        y = y0 + 34; o = np.maximum(o, seg(CX + x, y0, CX + x + 5, y + n * 45 - 40, 1.8) * .5)
        for i in range(n):
            sq = r.uniform(.42, 1.); cx = CX + x + i * .9 + r.normal(0, 1.5); q = np.hypot((X - cx) / (20 * sq), (Y - y) / 20); m = np.clip((1 - q) * 14, 0, 1); o = np.maximum(o, m * (.26 + .24 * np.clip(q, 0, 1) ** 4 + .16 * (1 - sq))); k += np.exp(-(((X - cx + 5 * sq) / (6 * sq)) ** 2 + ((Y - y + 6) / 7) ** 2)) * m * .12; y += 45
    return 1 - np.clip(o, 0, .86), k
CH = {'glass': glass, 'tubes': tubes, 'iron': iron, 'shells': shells}; six.THINGS.update(CH); T = 'glass'
def tex(): return (1 + noise(3, (1.2, .5), (5, .5), (38, .6)) * .009)[..., None]
def wall(a_, b_, ang=.6): t = np.clip(U * math.cos(ang) + V * math.sin(ang), 0, 1.4) / 1.4; return mix(C(*a_) * np.ones((H, W, 3)), C(*b_), t) * tex()
def sweep(st, end):   # 光顺着墙退出去；退到一半，后面已经是收场的颜色
    c = b(0, T)
    if st == 0: return c
    if st == 2: return end
    return mix(c, end, G(np.clip((X + (Y - 354) * .30 - 400) / 190, 0, 1), 8))
def calm(st): return sweep(st, wall((.90, .855, .785), (.815, .76, .69)))
def rosy(st): return sweep(st, wall((.83, .70, .64), (.60, .535, .575)))
def blue(st): return sweep(st, wall((.66, .69, .725), (.50, .535, .59)))
def edge(st):
    e = wall((.80, .745, .67), (.70, .64, .58)); t = X + (Y - 354) * .30; s = np.exp(-((t - 118) / 13) ** 2) * np.clip(1.15 - V, 0, 1); return sweep(st, e + C(.30, .235, .12) * (G(s, 2) + G(s, 34) * 1.3)[..., None])
def plank(st, lightfall, base):
    c = b(0, T)
    if st == 0: return c
    x0 = W * .46 if st == 1 else -60; g = noise(8, (1.0, .6), (3, .5), sx=60); p = C(*base) * (1 + g * (.012 if base[2] > .7 else .042) - .05 * V)[..., None]
    for y in (H * .335, H * .668): p *= (1 - .20 * np.exp(-((Y - y) / 2.6) ** 2) + .05 * np.exp(-((Y - y - 5.5) / 2.4) ** 2))[..., None]
    if lightfall:   # 斜斜一片窗光落在板上
        t, u = X + (Y - 354) * .30, Y - (X - 495) * .16; f = ((t > 330) & (t < 800) & (u < 560)).astype(float) * (1 - np.clip(8 - np.abs(t - 560), 0, 1)) * (1 - np.clip(7 - np.abs(u - 210), 0, 1)); p = p * (.93 + .10 * G(f, 13))[..., None] * mix(C(1., 1., 1.) * np.ones((H, W, 3)), C(1.02, .99, .94), G(f, 13))
    q = np.hypot(X - x0 - 118 if st == 2 else X - x0 - 58, Y - H / 2) / 19; p = p * (1 - .30 * np.clip((1 - q) * 6, 0, 1) * (.65 - .35 * (Y - H / 2) / 19))[..., None]; sh = np.exp(-np.clip(x0 - X, 0, None) / 20) * .42 * (X < x0); return mix(c * (1 - sh)[..., None], p, np.clip(X - x0, 0, 1))
STY = {'calm': calm, 'rosy': rosy, 'edge': edge, 'blue': blue, 'white': lambda s: plank(s, 1, (.925, .888, .825)), 'wood': lambda s: plank(s, 1, (.74, .605, .455))}
def go(j):
    k, n, i = j; c = b(i, n) if k == 't' else STY[n](i); out(c, i + 1).resize((550, 393), Image.LANCZOS).save(f'{OUT}/{n}{"" if k == "t" else "-"}{i}.jpg', quality=92)
if __name__ == '__main__':
    with ProcessPoolExecutor(7) as e: list(e.map(go, [('t', n, i) for n in CH for i in range(6)] + [('s', n, i) for n in STY for i in range(3)]))

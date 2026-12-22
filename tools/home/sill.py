# 首页窗影：窗格，窗台上放着书、杯子和一朵玫瑰
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from occluders import *
from PIL import Image, ImageDraw
D = np.clip(drops(5) / 2, 0, 1); one = np.ones((h, w)); SILL = h - 98
def poly(d, pts, x, y, a, k, fill=0):   # 以花托为原点、朝上画，再转到位
    c, s = math.cos(a), math.sin(a); d.polygon([(x + k * (px * c - py * s), y + k * (px * s + py * c)) for px, py in pts], fill=fill)
def curve(pts, n=14):   # 过点的圆滑闭合曲线
    out = []; m = len(pts)
    for i in range(m):
        p0, p1, p2, p3 = (pts[(i + j - 1) % m] for j in range(4))
        for q in range(n):
            t = q / n; out.append(tuple(.5 * (2 * p1[z] + (p2[z] - p0[z]) * t + (2 * p0[z] - 5 * p1[z] + 4 * p2[z] - p3[z]) * t * t + (3 * p1[z] - p0[z] - 3 * p2[z] + p3[z]) * t ** 3) for z in (0, 1)))
    return out
def rose(d, x, y, a, k):
    # 半开的一朵：花杯、两侧翻出来的外瓣、中间卷着的花心；瓣与瓣之间漏一点光，影子才认得出是玫瑰
    poly(d, curve([(0, 4), (-34, -14), (-50, -52), (-42, -88), (-14, -98), (14, -98), (42, -88), (50, -52), (34, -14)]), x, y, a, k)
    poly(d, curve([(-22, -14), (-58, -34), (-80, -66), (-70, -78), (-50, -70), (-30, -44)]), x, y, a, k)
    poly(d, curve([(22, -14), (56, -30), (82, -58), (74, -72), (52, -66), (30, -42)]), x, y, a, k)
    poly(d, curve([(-28, -84), (-22, -112), (2, -121), (26, -110), (30, -84), (0, -76)]), x, y, a, k)
    for g in ([(-44, -72), (-24, -40), (4, -26), (6, -31), (-18, -46), (-38, -76)], [(42, -78), (30, -52), (8, -40), (8, -46), (25, -57), (36, -80)], [(-16, -100), (-4, -86), (16, -90), (20, -102), (12, -96), (-3, -93), (-11, -103)]): poly(d, g, x, y, a, k, 215)
    for q in (-1, 1): poly(d, curve([(q * 4, 6), (q * 26, 4), (q * 46, 20), (q * 22, 16)]), x, y, a, k)   # 花萼
def stem(d, x, y, a, n, bend, leaves, size):
    for k in range(n):
        x2, y2 = x + math.cos(a) * 20, y + math.sin(a) * 20; d.line((x, y, x2, y2), fill=0, width=11); x, y, a = x2, y2, a + bend
        if k in leaves:
            q = leaves[k]; X, Y = x + math.cos(a + q) * 26, y + math.sin(a + q) * 26; d.line((x, y, X, Y), fill=0, width=7)
            leaf(d, X, Y, a + q, size, .62)
    return x, y, a
def turned(d, cx, y0, prof): d.polygon([(cx - r, y0 - y) for y, r in prof] + [(cx + r, y0 - y) for y, r in reversed(prof)], fill=0)
def books(d):   # 立着三本，高矮厚薄不一，最外面一本斜靠着；书与书之间留一线光
    for x0, wd, ht in ((716, 40, 164), (772, 32, 140)): d.rounded_rectangle((x0, SILL - ht, x0 + wd, SILL + 6), 4, fill=0)
    a = math.radians(13); c, s = math.cos(a), math.sin(a); x, y = 874, SILL + 4   # 书脚在右，书头靠向左边
    d.polygon([(x + px * c - py * s, y - px * s - py * c) for px, py in ((0, 0), (-28, 0), (-28, 148), (0, 148))], fill=0)
def cup(d, x, y):
    turned(d, x, y, [(0, 34), (8, 44), (76, 52)]); d.arc((x + 35, y - 69, x + 84, y - 18), -100, 115, fill=0, width=12)
def things(d):
    books(d); cup(d, 952, SILL)
    turned(d, 1106, SILL, [(0, 36), (12, 44), (60, 44), (88, 24), (112, 19), (118, 25)])
    p = stem(d, 1106, SILL - 110, -1.66, 4, .01, {1: .95, 2: -.95}, 58); rose(d, p[0], p[1], p[2] + math.pi / 2, 1.0)
def draw(fn):
    im = Image.new('L', (w, h), 255); fn(ImageDraw.Draw(im)); k = .86   # 整组收小：只是点缀
    im = im.transform((w, h), Image.AFFINE, (1 / k, 0, 1130 * (1 - 1 / k), 0, 1 / k, SILL * (1 - 1 / k)), Image.BICUBIC, fillcolor=255); return np.asarray(im, float) / 255
def window(): return G(panes(2, 3, 36), 2) * G(draw(things), 1)

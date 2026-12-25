# 圣诞那三天的窗影 home-mask-xmas.png：窗台上的玫瑰换成一棵小圣诞树，其余和 home-mask.png 一样
import os, sys
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
sys.path.insert(0, 'tools/home')
import sill
from sill import *

def tree(d, x, y):
    R = np.random.default_rng(4); top, base = y - 292, y - 84
    turned(d, x, y, [(0, 30), (6, 34), (48, 42), (54, 44), (60, 44)])   # 花盆
    d.rectangle((x - 7, y - 92, x + 7, y - 56), fill=0)
    for i in range(30):   # 一层层往下垂的枝，越往下越宽，之间漏一点光
        t = i / 29; yy = top + 18 + (base - top - 18) * t; r = 10 + 132 * t ** .9 * (1 - .26 * (i % 6) / 5)
        for q in (-1, 1):
            e = r * R.uniform(.86, 1.08); d.polygon([(x, yy - 15), (x + q * e * .55, yy - 1), (x + q * e, yy + 13 + 9 * t), (x + q * e * .6, yy + 10 + 5 * t), (x, yy + 12)], fill=0)
    d.polygon([(x + (27 if k % 2 == 0 else 11) * math.cos(-math.pi / 2 + k * math.pi / 5), top - 8 + (27 if k % 2 == 0 else 11) * math.sin(-math.pi / 2 + k * math.pi / 5)) for k in range(10)], fill=0)
    for fx, ft in ((-.38, .44), (.30, .36), (.05, .58), (-.55, .76), (.52, .70), (-.08, .84), (.2, .92)):   # 小灯透光
        X, Y = x + fx * 128 * (.35 + ft * .75), top + (base - top) * ft + 8; d.ellipse((X - 7, Y - 7, X + 7, Y + 7), fill=235)

def things(d):
    for x0, x1, ht in ((716, 752, 164), (764, 796, 140)): d.rounded_rectangle((x0, SILL - ht, x1, SILL + 6), 4, fill=0)
    cup(d, 900, SILL); tree(d, 1086, SILL)

sill.things = things
rgb = (np.clip(np.stack([sill.window(), D, np.ones((h, w))], -1), 0, 1) * 255).astype('uint8')
Image.fromarray(rgb).resize((w // 2, h // 2), Image.LANCZOS).save('App/Resources/home-mask-xmas.png', optimize=True)

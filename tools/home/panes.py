# 设置页六格窗的素材。用法：panes.py App/Resources
# → pane-0…5.jpg（顺序同 XRXPaneKind：同一面墙、同一只铁铃，六种光）、board.jpg（窗板）、board-light.png（落在窗板上的窗光，不跟着板走）
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from chimes import *
OUT = sys.argv[1]
DIM = (.50, .10, .10, .22, .46, .46)   # 左下角名字底下压暗多少：越亮的画面压得越多
def pane(k):
    s = np.exp(-(((X - 150) / 300) ** 2 + ((Y - H - 10) / 170) ** 2)); s = np.clip(s * 1.25, 0, 1)
    out(b(k, 'iron') * (1 - DIM[k] * s)[..., None], k + 1).resize((550, 393), Image.LANCZOS).save(f'{OUT}/pane-{k}.jpg', quality=92)
def board():
    g = noise(8, (1.0, .6), (3, .5), sx=60); p = C(.925, .888, .825) * .985 * (1 + g * .012 - .05 * V)[..., None]
    for y in (H * .335, H * .668): p *= (1 - .20 * np.exp(-((Y - y) / 2.6) ** 2) + .05 * np.exp(-((Y - y - 5.5) / 2.4) ** 2))[..., None]
    q = np.hypot(X - 84, Y - H / 2) / 19; p = p * (1 - .30 * np.clip((1 - q) * 6, 0, 1) * (.65 - .35 * (Y - H / 2) / 19))[..., None]
    p = p * (1 + .06 * np.exp(-((X - 3) / 3) ** 2))[..., None]   # 板的前沿
    out(p, 3).resize((550, 393), Image.LANCZOS).save(f'{OUT}/board.jpg', quality=92)
    t, u = X + (Y - 354) * .30, Y - (X - 495) * .16; f = ((t > 330) & (t < 800) & (u < 560)).astype(float) * (1 - np.clip(8 - np.abs(t - 560), 0, 1)) * (1 - np.clip(7 - np.abs(u - 210), 0, 1))
    a = Image.fromarray((G(f, 20) * .20 * 255).astype('uint8')).resize((550, 393), Image.LANCZOS); im = Image.new('RGB', a.size, (255, 247, 226)); im.putalpha(a); im.save(f'{OUT}/board-light.png', optimize=True)
def job(k): board() if k == 6 else pane(k)
if __name__ == '__main__':
    with ProcessPoolExecutor(7) as e: list(e.map(job, range(7)))

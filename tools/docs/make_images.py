# README 截图、活图标的一天、社交预览图。全部在 Mac 上渲染，不用真机桌面。
# 用法：先跑 tools/home/settings_page.sh 和 live_icon.sh，再 make_images.py <中文页目录> <英文页目录> <live-N.png 目录>
import sys, os
from PIL import Image, ImageDraw, ImageFilter, ImageEnhance, ImageFont
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
zh, en, live = sys.argv[1:4]
W = Image.open('App/Resources/PreviewWallpaper.jpg').convert('RGB')
F = lambda n: ImageFont.truetype('App/Resources/XiChuangSerif.otf', n)
def mask(s, r=.225):
    m = Image.new('L', (s * 4, s * 4)); ImageDraw.Draw(m).rounded_rectangle((0, 0, s * 4 - 1, s * 4 - 1), s * 4 * r, fill=255); return m.resize((s, s), Image.LANCZOS)
def glass(bg, soft, k, x, y, s):   # 和插件一样：糊开的壁纸 + 半透明的光；底下一点影子
    m = mask(s); sh = Image.new('L', bg.size); sh.paste(m, (x, y + s // 24)); sh = sh.filter(ImageFilter.GaussianBlur(s / 14)).point(lambda v: v * .45)
    bg.paste((8, 9, 18), (0, 0), sh); t = soft.crop((x, y, x + s, y + s)); l = Image.open(f'{live}/live-{k}.png').convert('RGBA').resize((s, s), Image.LANCZOS); t.paste(l, (0, 0), l); bg.paste(t, (x, y), m)
def wall(w, h, y=.24):
    i = W.resize((w, round(W.height * w / W.width)), Image.LANCZOS); top = min(int(i.height * y), i.height - h); return ImageEnhance.Brightness(i.crop((0, top, w, top + h))).enhance(1.25)
for lang, d in (('-zh', zh), ('', en)):
    for name, k in (('day', 0), ('night', 2)): Image.open(f'{d}/s{k}.png').convert('RGB').crop((0, 0, 860, 1864)).save(f'docs/screenshots/{name}{lang}.png', optimize=True)
    names = ['晴 7:30', '晴 12:00', '晴 16:20', '阴', '雨', '月光'] if lang else ['Clear 7:30', 'Clear 12:00', 'Clear 16:20', 'Overcast', 'Rain', 'Moonlight']
    b = wall(1720, 420); soft = ImageEnhance.Color(b.filter(ImageFilter.GaussianBlur(60))).enhance(1.8); T = ImageDraw.Draw(b)
    for i, k in enumerate((0, 2, 4, 6, 7, 8)):
        x = 95 + i * 270; glass(b, soft, k, x, 85, 180); T.text((x + 90, 322), names[i], font=F(30), fill=(235, 232, 228), anchor='mm')
    b.save(f'docs/screenshots/icon{lang}.png', optimize=True)
    c = wall(1280, 640, .2); soft = ImageEnhance.Color(c.filter(ImageFilter.GaussianBlur(60))).enhance(1.8); T = ImageDraw.Draw(c); glass(c, soft, 4, 150, 195, 250)
    T.text((490, 262), '西窗', font=F(104), fill=(248, 240, 228), anchor='lm')
    T.text((494, 372), '让桌面有天气、日光和月光' if lang else 'Weather, sunlight and moonlight', font=F(36), fill=(226, 218, 208), anchor='lm')
    if not lang: T.text((494, 422), 'on your home screen', font=F(36), fill=(226, 218, 208), anchor='lm')
    c.save(f'docs/social-preview{lang}.png', optimize=True)

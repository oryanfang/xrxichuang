# 首页素材：home-mask.png（R 窗格和窗台上的小东西，G 水珠 ÷2，B 没用）和只含所需文字的字体
# 用法：make_assets.py <SourceHanSerifCN-Light.otf>；字体改名是因为原名受 OFL 保留字体名约束
import sys, re, glob, os
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../..'))
sys.path.insert(0, 'tools/home')
import numpy as np
from PIL import Image
from occluders import *
from sill import window, D
rgb = (np.clip(np.stack([window(), D, np.ones((h, w))], -1), 0, 1) * 255).astype('uint8')
Image.fromarray(rgb).resize((w // 2, h // 2), Image.LANCZOS).save('App/Resources/home-mask.png', optimize=True)
from fontTools import subset
from fontTools.ttLib import TTFont
text = ''.join(re.findall(r'@"([^"]*)"', open('App/XRXHomeWords.m').read() + open('App/XRXHomeController.m').read()))
text += ''.join(chr(c) for c in range(32, 127)) + ''.join(bytes([a, b]).decode('gb2312', 'ignore') for a in range(0xB0, 0xD8) for b in range(0xA1, 0xFF))   # 一级常用字，地名用
o = subset.Options(); o.name_IDs = ['*']; o.notdef_outline = True; o.layout_features = ['*']
t = TTFont(sys.argv[1]); s = subset.Subsetter(o); s.populate(text=text + '西窗0123456789:，。、'); s.subset(t)
for n in list(t['name'].names):
    if n.nameID in (1, 3, 4, 6, 16): n.string = 'XiChuangSerif'
    elif n.nameID in (2, 17): n.string = 'Regular'
c = t['CFF '].cff; c.fontNames = ['XiChuangSerif']; d = c.topDictIndex[0]
for k in ('FullName', 'FamilyName'):
    if hasattr(d, k): setattr(d, k, 'XiChuangSerif')
t.save('App/Resources/XiChuangSerif.otf')
print(len(t.getGlyphOrder()), 'glyphs', os.path.getsize('App/Resources/XiChuangSerif.otf') // 1024, 'KB', rgb.shape)

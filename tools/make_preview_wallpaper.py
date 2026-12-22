# 预览页壁纸（App/Resources/PreviewWallpaper.jpg）：偏暗的蓝灰渐变 + 很柔的云和三层远山（夜空色）。
# 中等亮度会吃掉暖色亮边，压暗让亮边跳出来；平整、低对比；有形状，大雨「窗外糊」时才看得出糊。用法：python3 tools/make_preview_wallpaper.py App/Resources/PreviewWallpaper.jpg
import numpy as np, sys
from PIL import Image, ImageFilter, ImageDraw
W,H=1290,2796
rng=np.random.default_rng(7)
y=np.linspace(0,1,H)[:,None]
def lerp(a,b,t): return np.array(a)[None,None,:]*(1-t[...,None])+np.array(b)[None,None,:]*t[...,None]
# 天空：上偏灰蓝，往下略亮略暖
t=np.broadcast_to(y,(H,W))
img=lerp((34,42,58),(78,80,88),t**1.1)
img=Image.fromarray(img.clip(0,255).astype(np.uint8))
# 云：几团很淡的亮色，糊得很开
cloud=Image.new('L',(W,H),0); d=ImageDraw.Draw(cloud)
for cx,cy,rx,ry in [(250,560,380,90),(900,420,300,70),(700,880,420,100),(150,1150,260,60),(1050,1050,240,55)]:
    for k in range(6):
        ox,oy=rng.normal(0,rx*0.35),rng.normal(0,ry*0.4)
        d.ellipse([cx+ox-rx*0.6,cy+oy-ry,cx+ox+rx*0.6,cy+oy+ry],fill=255)
cloud=cloud.filter(ImageFilter.GaussianBlur(70))
img=Image.composite(Image.new('RGB',(W,H),(96,104,120)),img,cloud.point(lambda v:int(v*0.45)))
# 远山：三层，越近越深，边缘柔
def ridge(base,amp,seed,color,blur,alpha):
    r=np.random.default_rng(seed); xs=np.arange(W)
    h=np.zeros(W)
    for f,a in [(1.2,1),(2.7,0.5),(6.1,0.22),(13,0.08)]:
        h+=a*np.sin(xs/W*2*np.pi*f+r.uniform(0,6.28))
    top=base-amp*h/1.8
    m=(np.arange(H)[:,None]>=top[None,:]).astype(np.uint8)*int(255*alpha)
    mask=Image.fromarray(m).filter(ImageFilter.GaussianBlur(blur))
    return Image.composite(Image.new('RGB',(W,H),color),img,mask)
img=ridge(1500,170,1,(58,66,80),10,0.85)
img=ridge(1800,150,2,(44,51,64),8,0.9)
img=ridge(2150,130,3,(30,36,46),6,0.95)
# 轻微颗粒，免得色带
a=np.asarray(img).astype(np.float32)+rng.normal(0,1.2,(H,W,1))
Image.fromarray(a.clip(0,255).astype(np.uint8)).save(sys.argv[1],quality=90)

# 窗格、窗外的树枝、纱帘、玻璃上的水珠：各是一层遮挡，1 = 透光，0 = 挡住
import numpy as np, math
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter as G
w,h=1300,2100
def layer(fn):
    im=Image.new('L',(w,h),255); fn(ImageDraw.Draw(im)); return np.asarray(im,float)/255
def panes(cols,rows,mu):
    def f(d):
        d.rectangle((0,0,w,h),fill=0)
        cw=(w-160)/cols; rh=(h-160)/rows
        for c in range(cols):
            for r in range(rows): d.rectangle((80+c*cw+mu/2,80+r*rh+mu/2,80+(c+1)*cw-mu/2,80+(r+1)*rh-mu/2),fill=255)
    return layer(f)
def leaf(d,x,y,a,L,fat):
    p=[]
    for s in (1,-1):
        for t in (np.linspace(0,1,14) if s==1 else np.linspace(1,0,14)):
            o=s*fat*L*math.sin(math.pi*t**.8)*.5; b=.12*L*math.sin(math.pi*t)
            p.append((x+t*L*math.cos(a)-(o+b)*math.sin(a),y+t*L*math.sin(a)+(o+b)*math.cos(a)))
    d.polygon(p,fill=0)
def branch(seed,starts):
    R=np.random.default_rng(seed)
    def f(d):
        for x,y,a,n,L in starts:
            for i in range(n):
                nx,ny=x+34*math.cos(a),y+34*math.sin(a); d.line((x,y,nx,ny),fill=0,width=max(3,int(9*(1-i/n))))
                x,y=nx,ny; a+=R.normal(0,.09)+.012
                for s in (1,-1):
                    if R.random()<.8: leaf(d,x,y,a+s*R.uniform(.5,1.15),L*R.uniform(.65,1.15)*(1-.45*i/n),R.uniform(.34,.48))
    return layer(f)
def sheer(x0,seed):
    R=np.random.default_rng(seed); X,Y=np.meshgrid(np.arange(w),np.arange(h)); e=x0+70*np.sin(Y/520+1)+50*(Y/h)**2*3
    u=(X-e)/70; fold=.62+.2*np.sin(u*2.1+.5*np.sin(Y/600))+.1*np.sin(u*4.7+1)
    return np.where(X>e,np.clip(fold,.3,.92),1.)
def drops(seed):
    R=np.random.default_rng(seed); a=np.ones((h,w)); X=np.arange(w); Y=np.arange(h)
    def put(x,y,r):
        x0,x1,y0,y1=int(max(0,x-3*r)),int(min(w,x+3*r)),int(max(0,y-3*r)),int(min(h,y+4*r))
        if x1<=x0 or y1<=y0: return
        sx=(X[x0:x1]-x)[None]/r; sy=((Y[y0:y1]-y)/r)[:,None]; sx=sx*(1+.32*np.clip(-sy,0,1.6))   # 上窄下宽
        q=np.hypot(sx,sy/1.3); a[y0:y1,x0:x1]*=1-.5*np.clip((1.1-q)*2.2,0,1)
        a[y0:y1,x0:x1]+=.62*np.exp(-(sx/.36)**2-((sy-.42)/.36)**2)   # 光从水珠下半边聚出来
    for _ in range(420): put(R.uniform(0,w),R.uniform(0,h),R.uniform(3,7))
    for _ in range(60): put(R.uniform(0,w),R.uniform(0,h),R.uniform(8,17))
    for _ in range(11):
        x,y=R.uniform(80,w-80),R.uniform(-100,h*.5)
        for _ in range(R.integers(16,44)): put(x,y,R.uniform(3,6)); y+=R.uniform(16,38); x+=R.normal(0,2.2)
        put(x,y+12,R.uniform(14,20))
    return a

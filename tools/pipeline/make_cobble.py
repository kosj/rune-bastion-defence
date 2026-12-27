"""Tileable cobblestone road texture (assets/textures/terrain_cobble.png), made in code: run from the repo root."""
import numpy as np
from PIL import Image, ImageFilter
rng=np.random.default_rng(7); N=512; G=13
pts=[]
for j in range(G):
    for i in range(G):
        pts.append(((i+.5*(j%2)+.5+rng.uniform(-.2,.2))/G*N%N,(j+.5+rng.uniform(-.2,.2))/G*N))
pts=np.array(pts); y,x=np.mgrid[0:N,0:N].astype(float)
wx=x+3*np.sin(y/N*2*np.pi*3)+2*np.sin(x/N*2*np.pi*5); wy=y+3*np.sin(x/N*2*np.pi*4)
d1=np.full((N,N),1e9);d2=d1.copy();idx=np.zeros((N,N),int)
for k,(px,py) in enumerate(pts):
    dx=np.abs(wx-px);dx=np.minimum(dx,N-dx);dy=np.abs(wy-py);dy=np.minimum(dy,N-dy)
    d=np.hypot(dx,dy*1.08);c=d<d1;d2=np.where(c,d1,np.minimum(d2,d));idx=np.where(c,k,idx);d1=np.where(c,d,d1)
e=d2-d1  # distance to the joint
def noise(f,s):
    r=np.random.default_rng(s).normal(size=(N,N));F=np.fft.fft2(r);fx=np.fft.fftfreq(N)[:,None]*N;fy=np.fft.fftfreq(N)[None]*N
    F*=np.exp(-((fx**2+fy**2)/(2*f*f)));o=np.fft.ifft2(F).real;return (o-o.mean())/o.std()
stone=np.clip((e-3.2)/9,0,1); bump=np.sqrt(np.clip(e/17,0,1))
tone=rng.uniform(.8,1.12,len(pts))[idx]; hue=rng.uniform(-1,1,len(pts))[idx]
gx=np.gradient(bump,axis=1)*9;gy=np.gradient(bump,axis=0)*9
light=1+np.clip(-gx*.35-gy*.55,-.28,.3)
b=.66*tone*light*(.74+.3*bump)*(1+.035*noise(60,1)+.05*noise(12,2))
col=np.stack([b*(1.0+.035*hue),b*(.965+.01*hue),b*(.9-.03*hue)],-1)
joint=np.array([.36,.33,.27])*(1+.12*noise(40,3))[...,None]; moss=np.clip(noise(5,4)*.5-.1,0,1)[...,None]
joint=joint*(1-moss*.6)+np.array([.3,.38,.2])*moss*.6
col=joint*(1-stone[...,None])+col*stone[...,None]
im=Image.fromarray((np.clip(col,0,1)*255).astype('uint8')); im.save('assets/textures/terrain_cobble.png',optimize=True); print(im.size)

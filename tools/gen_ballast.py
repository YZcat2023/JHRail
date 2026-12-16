"""Bake independent layered rock silhouettes onto a periodic height field."""
from pathlib import Path
import numpy as np
from scipy.ndimage import gaussian_filter
from PIL import Image

out = Path(__file__).resolve().parents[1] / 'assets/textures/terrain'
rng = np.random.default_rng(1765)
n = 512
h = np.zeros((n,n))
tone = np.full_like(h,100)
warm = np.zeros_like(h)
alpha = np.full_like(h,72)
# Each stone has its own clipping planes and tilted crown. Wrap stamps at tile edges.
for count, size, level in [(5500,4,0), (2450,6,2), (1150,8,5)]:
    for _ in range(count):
        radius = size*rng.uniform(.65,1.3)
        extent = int(radius*1.6)+1
        y,x = np.mgrid[-extent:extent+1,-extent:extent+1]
        row,col = rng.integers(n,size=2)
        index = ((row+y)%n,(col+x)%n)
        angle = rng.uniform(0,np.pi)
        u = x*np.cos(angle)+y*np.sin(angle)
        v = (y*np.cos(angle)-x*np.sin(angle))*rng.uniform(1,2.15)
        k = rng.integers(5,9)
        a = (np.arange(k)+rng.uniform(-.27,.27,k))*2*np.pi/k
        planes = rng.uniform(.64,1.04,k)[:,None,None]*radius
        edge = (planes-np.cos(a[:,None,None])*u-np.sin(a[:,None,None])*v).min(0)
        edge += rng.normal(0,.24,x.shape)
        cap = radius*rng.uniform(.32,.76)+u*rng.uniform(-.36,.36)+v*rng.uniform(-.3,.3)
        z = level+rng.uniform(-1,1)+np.minimum(edge*1.35,cap)
        visible = (edge>0) & (z>h[index])
        dest = tuple(axis[visible] for axis in index)
        h[dest] = z[visible]
        tone[dest] = rng.normal(218,29)
        warm[dest] = rng.normal(2,6)
        alpha[dest] = rng.uniform(88,255) if level else 73

blur = lambda arr,s: gaussian_filter(arr,s,mode='wrap')
# Local occlusion darkens recesses without drawing an outline around every stone.
ao = np.clip(.91+.105*(h-blur(h,3))+.045*(h-blur(h,8)),.31,1.06)
tone = tone*ao+rng.normal(0,12,h.shape)
h = blur(h+rng.normal(0,.22,h.shape),.6)
y,x = [(np.roll(h,-1,a)-np.roll(h,1,a))*.5 for a in (0,1)]
normal = np.stack([-x,y,np.ones_like(x)],-1)
normal /= np.linalg.norm(normal,axis=-1,keepdims=True)
rgba = np.stack([tone+warm,tone,tone-warm,alpha],-1)
for name,data in [('ballast',rgba),('ballast_normal',127.5*(normal+1))]:
    Image.fromarray(data.clip(0,255).astype('uint8')).save(out/(name+'.png'))

"""Generate linear-data grime maps in unwrapped coach coordinates (m).
R: deposits. G: streaks. B: exposed metal/oxide. No lighting baked in.
"""
from pathlib import Path
import numpy as np
from PIL import Image

def bake(path,vents,ac,seed):
    rng=np.random.default_rng(seed)
    W,H=640,4096
    x=np.linspace(-1.6,1.6,W,dtype=np.float32)[None,:]
    z=np.linspace(-12,12,H,dtype=np.float32)[:,None]
    def noise(pitch_x,pitch_z):
        raw=rng.random((max(2,round(24/pitch_z)),max(2,round(3.2/pitch_x))),dtype=np.float32)
        return np.array(Image.fromarray(raw).resize((W,H),Image.Resampling.BICUBIC)).clip(0,1)
    def fall(d,s):
        return np.exp(-np.square(np.clip(d/s,-9,9)))
    # Broken broad patches, edge grime and fine pitting at different length scales.
    haze=noise(1.37,2.38)
    cloud=noise(.32,.54)
    blot=noise(.102,.121)
    grit=noise(.022,.023)
    speck=noise(.006,.006)
    grain=(.47*blot+.33*grit+.2*speck)
    dust=.035+.29*haze+.27*cloud+.32*grain+.075*speck
    dust+=fall(abs(x)-1.51,.086)*(.2+.58*blot)
    rust=np.zeros_like(dust)
    drip=np.zeros_like(dust)
    # Gravity flows transversely down the camber, not along the coach.
    for side in (-1,1):
        for k in range(89):
            src=rng.uniform(.25,1.47)
            at=rng.uniform(-11.67,11.67)
            length=rng.uniform(.055,.54)
            width=rng.uniform(.006,.038)
            dx=x*side-src
            sl=slice(max(0,int((at+11.79)*H/24)),min(H,int((at+12.21)*H/24)))
            runoff=z[sl]-at+dx*rng.normal(0,.039)+.012*(blot[sl]-.5)
            drip[sl]+=fall(runoff,width)*fall(dx-.23*length,length*.68)*rng.uniform(.06,.41)
    def fitting(x0,z0,radius,reach):
        sl=slice(max(0,int((z0+11.4)*H/24)),min(H,int((z0+12.6)*H/24)))
        a=x-x0
        b=z[sl]-z0
        r=np.sqrt(a*a+b*b)
        depo=fall(r-radius,.035+radius*.17)
        dust[sl]+=depo*(.37+grain[sl])+.34*fall(r,.255)
        rust[sl]+=depo*np.clip(grit[sl]+blot[sl]-.76,0,1)
        for side in ([-1,1] if x0==0 else [np.sign(x0)]):
            for _ in range(5):
                u=side*a
                channel=b+rng.uniform(-radius,radius)+.017*(cloud[sl]-.5)+u*rng.normal(0,.054)
                trail=fall(channel,rng.uniform(.006,.033))*fall(u,reach)*np.clip(u*34,0,1)
                drip[sl]+=trail*rng.uniform(.33,.86)
                rust[sl]+=trail*grain[sl]*rng.uniform(.08,.38)
    for vx,row in vents:
        for vz in row:fitting(vx,vz,.105,.62)
    for e in (-1,1):
        # Rim crevices and clamp rust follow the actual hatch/AC footprint.
        inner,outer,half=(8.381,11.523,1.069) if ac else (10.49,11.5,1.105)
        dz=z*e
        cover=(dz>=inner)&(dz<=outer)&(abs(x)<half)
        dust[cover]*=.76
        edge=np.maximum(abs(x)-half,abs(dz-(inner+outer)*.5)-(outer-inner)*.5)
        rim=fall(edge,.029+.033*grain)
        dust+=rim*(.25+.46*blot)
        rust+=rim*np.clip(2*grain-.87,0,1)
        if not ac:
            for px in np.linspace(-1.03,1.03,9):
                for v in (inner,outer):fitting(px,e*v,.016,.115)
            for vz in np.linspace(10.62,11.37,4):
                for side in (-1,1):fitting(side*half,e*vz,.025,.17)
    joint=fall((z+.8)%1.6-.8,.03+.042*grain)*(np.abs(z)<9.78)
    dust+=joint*(.09+.31*blot)
    rust+=joint*np.maximum(0,2.9*grain-1.6)
    dust=np.clip(dust*(.54+.82*grain),0,1)
    drip*=.45+grain
    rust=np.clip(rust*1.52,0,1)
    rgb=np.stack([dust,drip,rust],axis=2)
    Image.fromarray((rgb.clip(0,1)*255).astype('uint8')).save(Path(path))

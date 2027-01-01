"""Render orthographic CRH1 contact sheets and registered 50% overlays from paired GLBs."""
from pathlib import Path
import sys
import numpy as np
from PIL import Image,ImageDraw,ImageFont
import cv2,io,struct,json


def read(path):
    data=path.read_bytes()
    assert data[:4]==b'glTF' and len(data)==struct.unpack_from('<I',data,8)[0]
    length=struct.unpack_from('<I',data,12)[0]
    doc=json.loads(data[20:20+length])
    binary=data[28+length:]
    def buf(i):
        view=doc['bufferViews'][i]
        return binary[view['byteOffset']:view['byteOffset']+view['byteLength']]
    def array(i,width):
        ac=doc['accessors'][i]
        return np.frombuffer(buf(ac['bufferView']),'<f4' if width>1 else '<u4').reshape(-1,width)
    tex=[np.array(Image.open(io.BytesIO(buf(im['bufferView']))).convert('RGB')) for im in doc.get('images',[])]
    result=[]
    for mesh in doc['meshes']:
        for prim in mesh['primitives']:
            att=prim['attributes']
            faces=array(prim['indices'],1).reshape(-1,3)
            pos=array(att['POSITION'],3)[faces]
            normals=array(att['NORMAL'],3)[faces]
            uv=array(att['TEXCOORD_0'],2)[faces]
            cross=np.cross(pos[:,1]-pos[:,0],pos[:,2]-pos[:,0])
            assert np.all((cross*normals.mean(1)).sum(1)>0)
            assert np.isfinite(pos).all()
            m=doc['materials'][prim['material']]
            p=m['pbrMetallicRoughness']
            if 'baseColorTexture' in p:
                image=tex[p['baseColorTexture']['index']]
                col=None
            else:
                image=None
                col=np.power(p['baseColorFactor'][:3],1/2.2)*255
            result.append((pos,normals,uv,image,col,m['name']))
    return result


def render(data,axis,car):
    size=(660,540) if axis==2 else (3040,540 if axis==0 else 410)
    scale=108.
    img=np.full((size[1],size[0],3),[234,239,241],np.uint8)
    depth=np.full(img.shape[:2],-1e5)
    for pos,norm,uv,tex,col,name in data:
        xy=pos[:,:,[0 if axis==2 else 2,0 if axis==1 else 1]].copy()
        xy[:,:,0]*=scale
        xy[:,:,1]*=-scale
        xy+=np.array([size[0]*.5,size[1]*.5 if axis==1 else size[1]-6])
        z=pos[:,:,axis]*(-1 if axis==2 and car!=8 else 1)
        face=np.cross(pos[:,1]-pos[:,0],pos[:,2]-pos[:,0])
        lit=np.clip(.76+.23*norm[:,:,1].mean(1)+.17*abs(norm[:,:,0].mean(1))+.10*abs(norm[:,:,2].mean(1)),.35,1.05)
        for i in np.where(face[:,axis]*(-1 if axis==2 and car!=8 else 1)>1.e-7)[0]:
            q=xy[i]
            x0,y0=np.maximum(0,np.floor(q.min(0)).astype(int))
            x1,y1=np.minimum(size,np.ceil(q.max(0)).astype(int)+1)
            if x1<=x0 or y1<=y0:continue
            a,b,c=q
            u=b-a;v=c-a
            det=u[0]*v[1]-u[1]*v[0]
            if abs(det)<.05:continue
            y,x=np.ogrid[y0:y1,x0:x1]
            f=((x-a[0])*v[1]-(y-a[1])*v[0])/det
            g=((y-a[1])*u[0]-(x-a[0])*u[1])/det
            h=1-f-g
            zz=f*z[i,1]+g*z[i,2]+h*z[i,0]
            plane=depth[y0:y1,x0:x1]
            mask=(f>=-.0001)&(g>=-.0001)&(h>=-.0001)&(zz>=plane)
            if not mask.any(): continue
            plane[mask]=zz[mask]
            if tex is not None:
                st=np.stack([h[mask],f[mask],g[mask]],1)@uv[i]
                pix=tex[(st[:,1]*tex.shape[0]).astype(int)%tex.shape[0],(st[:,0]*tex.shape[1]).astype(int)%tex.shape[1]]
            else:
                pix=col
            img[y0:y1,x0:x1][mask]=np.clip(pix*lit[i],0,255).astype(np.uint8)
    assert (depth>-1.e5).mean()>.19, (car,axis)
    return Image.fromarray(img)


def main(folder,reference):
    rows=json.loads((folder/'cars.json').read_text())
    output=folder/'三视图'
    comparison= folder/'对照分析-非成品'
    comparison.mkdir(exist_ok=True)
    output.mkdir(exist_ok=True)
    summary=Image.new('RGB',(1640,8*272+120),'#f9fbfc')
    ds=ImageDraw.Draw(summary)
    ds.text((34,25),'CRH1   /   01 — 08      •      SIDE ELEVATIONS',font=ImageFont.load_default(size=35),fill='#0b3651')
    for row in rows:
        n=row['car']
        print('DRAW',n,flush=True)
        src=read(reference/'转换原模'/f'CRH1_{n}.glb')
        model=read(folder/'重建模型'/f'CRH1_{n}_LOD0.glb')
        for l in [1,2]:
            read(folder/'远近细节'/f'CRH1_{n}_LOD{l}.glb')
        sheet=Image.new('RGB',(3900,1180),'#f9fbfc')
        overlay=sheet.copy()
        for axis,off in [(0,(40,110)),(1,(40,706)),(2,(3160,110))]:
            before=render(src,axis,n)
            after=render(model,axis,n)
            sheet.paste(after,off)
            overlay.paste(Image.blend(before,after,.5),off)
            if not axis:
                summary.paste(after.resize((1472,261),Image.Resampling.LANCZOS),(130,99+272*(n-1)))
                ds.text((34,210+272*(n-1)),f'{n:02d}',font=ImageFont.load_default(size=31),fill='#12567d')
        for label,canvas in [('MODEL',sheet),('50%-OVERLAY',overlay)]:
            draw=ImageDraw.Draw(canvas)
            draw.text((40,24),f'CRH1    /    {n:02d}       {label}       |       SIDE   +   ROOF   +   END      /      108 px per metre',font=ImageFont.load_default(size=44),fill='#0b3651')
            canvas.save((output if label=='MODEL' else comparison)/f'{n:02d}_{label}.png')
    summary.save(folder/'CRH1_01-08.png')

if __name__=='__main__':
    main(Path(sys.argv[1]),Path(sys.argv[2]))

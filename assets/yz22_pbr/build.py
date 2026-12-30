from pathlib import Path
import json,struct,io,sys
import numpy as np
from PIL import Image
source=Path(sys.argv[1])
out=Path(sys.argv[2])
age=float(sys.argv[3]) if len(sys.argv)>3 else .55
seed=int(sys.argv[4]) if len(sys.argv)>4 else 22
out.mkdir(exist_ok=True)
def build(level):
 p=source if level==0 else source.with_name('YZ22_LOD1.gltf')
 g=json.loads(p.read_text('utf-8-sig'))
 import numpy as np
 data=p.with_suffix('.bin').read_bytes()
 def arr(i):
  a=g['accessors'][i];v=g['bufferViews'][a['bufferView']]
  d=np.dtype({5123:'<u2',5125:'<u4',5126:'<f4',5121:'u1'}[a['componentType']])
  n={'VEC3':3,'SCALAR':1,'VEC2':2}[a['type']]
  return np.ndarray((a['count'],n),d,data,v.get('byteOffset',0)+a.get('byteOffset',0),(v.get('byteStride',n*d.itemsize),d.itemsize))
 def pts(a):return arr(a['attributes']['POSITION'])[arr(a['indices']).flatten()]
 buf=bytearray(data)
 def add(b):
  buf.extend(bytes(-len(buf)%4))
  g['bufferViews'].append(dict(buffer=0,byteOffset=len(buf),byteLength=len(b)))
  buf.extend(b)
  return len(g['bufferViews'])-1
 def accessor(x):
  x=np.asarray(x,dtype='<f4')
  g['accessors'].append(dict(bufferView=add(x.tobytes()),componentType=5126,type='VEC3',count=len(x),min=x.min(0).tolist(),max=x.max(0).tolist()))
  return len(g['accessors'])-1
 def png(im):
  stream=io.BytesIO()
  im.save(stream,format='PNG')
  return dict(bufferView=add(stream.getvalue()),mimeType='image/png')
 for i,img in enumerate(g['images']):
  g['images'][i]=png(Image.open(p.parent/img['uri']))
 def mat(name,metal,rough,base=None):
  m=json.loads(json.dumps(g['materials'][base])) if base!=None else {'pbrMetallicRoughness':{'baseColorFactor':[.32,.29,.24,1]}}
  m['name']=name
  m['pbrMetallicRoughness'].update(metallicFactor=metal,roughnessFactor=rough)
  g['materials'].append(m)
  return len(g['materials'])-1
 steel=mat('Forged steel',.72,.39,2)
 frame=mat('Truck paint',.18,.68,2)
 trim=mat('Brushed hardware',.79,.32)
 for m in g['materials'][:4]:
  m['pbrMetallicRoughness']['roughnessFactor']=.12 if m.get('alphaMode')=='BLEND' else .43
 main=g['nodes'][0]
 for n in g['nodes']:
  if 'mesh' not in n:continue
  mesh=g['meshes'][n['mesh']]
  for a in mesh['primitives']:
   if 'indices' not in a:continue
   if n['name'].startswith('WHEELS'):a['material']=steel
   elif n['name'].startswith('BOGIE'):a['material']=frame
 if level==2:
  main['children']=[i for i in main.get('children',[]) if g['nodes'][i]['name'] not in ('INNER','SHUIPAI')]
  for n in g['nodes']:
   if n['name'].startswith('BOGIE'):
    points=[]
    norms=[]
    for side in (-1,1):
     for axis in range(3):
      for sign in (-1,1):
       normal=np.eye(3)[axis]*sign
       x=np.eye(3)[(axis+1)%3]
       y=np.cross(normal,x)
       for i,j in ((-1,-1),(1,-1),(1,1),(-1,-1),(1,1),(-1,1)):
        points.append([side*1.12,.54,0]+(normal+i*x+j*y)*[.16,.19,1.62])
        norms.append(normal)
    g['meshes'][n['mesh']]['primitives']=[dict(attributes=dict(POSITION=accessor(points),NORMAL=accessor(norms)),material=trim)]
 def texture(im):
  g['textures'].append(dict(source=len(g['images'])))
  g['images'].append(png(im))
  return dict(index=len(g['textures'])-1)
 # Bake in vehicle coordinates by rasterizing the side UV islands.
 paint=mat('Enamel',0,.38,2)
 pm=g['materials'][paint]['pbrMetallicRoughness']
 im=Image.open(p.parent/'YZ22.png').convert('RGBA')
 pixels=np.array(im)
 w,h=im.size
 dirt=np.zeros((h,w),np.float32)
 rng=np.random.default_rng(seed)
 streak=rng.random(3000)**5
 for a in g['meshes'][main['mesh']]['primitives']:
  if a['material']!=2:continue
  a['material']=paint
  xyz=pts(a).reshape(-1,3,3)
  uv=arr(a['attributes']['TEXCOORD_0'])[arr(a['indices']).flatten()].reshape(-1,3,2)*[w,h]
  for pos,t in zip(xyz,uv):
   if min(abs(pos[:,0]))<1.4 or np.ptp(pos[:,0])>.14:continue
   l,b=np.maximum(t.min(0).astype(int),0)
   r,u=np.minimum(t.max(0).astype(int)+1,[w,h])
   if r<=l or u<=b:continue
   A=np.c_[t,np.ones(3)]
   if abs(np.linalg.det(A))<.01:continue
   j,i=np.mgrid[b:u,l:r]
   weights=np.stack([i+.5,j+.5,i*0+1],-1)@np.linalg.inv(A)
   _,y,z=np.moveaxis(weights@pos,-1,0)
   rain=streak[np.clip(((z+13)*110).astype(int),0,2999)]
   dust=np.clip((1.95-y)*1.2,0,1)
   stain=age*(.46*dust+.18*rain*np.clip(3.65-y,0,1)+.08*rng.random(y.shape))
   d=dirt[b:u,l:r]
   np.maximum(d,stain*(weights.min(-1)>=-.001),out=d)
 pixels[:,:,:3]=pixels[:,:,:3]*(1-dirt[:,:,None])+dirt[:,:,None]*[108,80,55]
 pm['baseColorTexture']=texture(Image.fromarray(pixels))
 orm=np.full((h,w,3),255,np.uint8)
 orm[:,:,1]=np.clip(96+210*dirt,0,255)
 pm.update(roughnessFactor=1,metallicRoughnessTexture=texture(Image.fromarray(orm)))
 # Brake dust settles on the running gear.
 base=np.array(im)
 grain=rng.random((h,w))
 coating=age*(.19+.24*grain)[:,:,None]
 base[:,:,:3]=base[:,:,:3]*(1-coating)+coating*[118,95,76]
 g['materials'][frame]['pbrMetallicRoughness']['baseColorTexture']=texture(Image.fromarray(base))
 # Roof drip rails and paired entrance grab bars.
 verts=[]
 normals=[]
 def rod(start,end,r,sides):
  v=np.subtract(end,start)
  v=v/np.linalg.norm(v)
  x=np.array([1.,0,0]) if abs(v[0])<.9 else np.array([0.,1,0])
  ring=[x*np.cos(t)+np.cross(v,x)*np.sin(t) for t in np.linspace(0,2*np.pi,sides+1)]
  for a,b in zip(ring,ring[1:]):
   for c,k in [(start,a),(start,b),(end,b),(start,a),(end,b),(end,a)]:
    verts.append(c+r*k)
    normals.append(k)
 for s in (-1,1):
  if level<2:rod([s*1.549,3.57,-11.69],[s*1.549,3.57,11.69],.018,10 if level==0 else 4)
  if level==0:
   for z in [-11.64,-10.84,10.84,11.64]:
    rod([s*1.595,1.31,z],[s*1.595,2.42,z],.015,12)
    for y in (1.31,2.42):
     rod([s*1.52,y,z],[s*1.595,y,z],.015,10)
 if verts:
  def flush(material):
   g['meshes'][main['mesh']]['primitives'].append(dict(attributes=dict(POSITION=accessor(verts),NORMAL=accessor(normals)),material=material))
   verts.clear()
   normals.clear()
  flush(trim)
  rib=mat('Pressed green enamel',0,.47)
  g['materials'][rib]['pbrMetallicRoughness']['baseColorFactor']=[.021,.103,.054,1]
  for side in (-1,1):
   for height in (1.43,1.74,3.39):
    rod([side*1.548,height,-10.45],[side*1.548,height,10.45],.017,8 if level==0 else 4)
  flush(rib)
  rubber=mat('Gangway rubber',0,.81)
  g['materials'][rubber]['pbrMetallicRoughness']['baseColorFactor']=[.016,.018,.017,1]
  for side in (-1,1):
   for j in range(5 if level==0 else 1):
    z=side*(12.18-.074*j)
    radius=.065 if j==0 else .043
    for x in (-.59,.59):
     rod([x,1.15,z],[x,3.52,z],radius,8)
    for y in (1.2,3.47):
     rod([-.59,y,z],[.59,y,z],radius,8)
   if level==0:
    for x in (-.38,.38):
     path=[[x*(1-.68*t),.93-.46*np.sin(t*np.pi),side*(11.8+.49*t)] for t in np.linspace(0,1,15)]
     for a,b in zip(path,path[1:]):
      rod(a,b,.027,8)
  flush(rubber)

 g['buffers']=[dict(byteLength=len(buf))]
 js=json.dumps(g,separators=(',',':')).encode()
 js+=b' '*(-len(js)%4)
 buf.extend(bytes(-len(buf)%4))
 (out/f'Coach{level}.glb').write_bytes(struct.pack('<4sIIII',b'glTF',2,28+len(js)+len(buf),len(js),0x4e4f534a)+js+struct.pack('<II',len(buf),0x004e4942)+buf)
 def count(i):
  n=g['nodes'][i]
  return sum(count(j) for j in n.get('children',[]))+sum(g['accessors'][a.get('indices',a['attributes']['POSITION'])]['count']//3 for a in g['meshes'][n['mesh']]['primitives'])
 print(level,count(0),dirt.max(),[n['name'] for n in g['nodes']])
for level in range(3):build(level)

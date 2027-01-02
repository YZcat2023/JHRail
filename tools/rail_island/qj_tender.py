"""Build the 3461 tender. Run python -B tools/rail_island/qj_tender.py <scratch>.
Drawing coordinates are +X to locomotive, +Y up, +Z transverse in metres.
The 5 driving axles give ~15.7 px/m on the supplied 3461 elevation.
"""
from collections import defaultdict
from pathlib import Path
import math
import subprocess
import sys
import numpy as np
from clean import write, read

ROOT = Path(__file__).resolve().parents[2]
RADIUS = .55
X,Y,Z = np.eye(3)
COLOURS = {
    'Tank':('25262b',.47,.22), 'Lip':('33343a',.43,.34),
    'Beam':('a82420',.51,.19), 'Ruby':('b32822',.45,.21),
    'Coal':('131419',.83,.08), 'CoalDust':('1b1c20',.73,.11),
    'Soot':('17191c',.76,.11), 'Frame':('28292e',.60,.30),
    'Rubber':('1f1f20',.85,.01), 'Iron':('444143',.48,.46),
    'Bolt':('686567',.41,.63), 'Tread':('8a8882',.29,.79),
    'Tyre':('812421',.49,.32), 'Brass':('876646',.37,.54),
}
parts = defaultdict(list)


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def faces(mat, triangles, normals=None):
    p = np.asarray(triangles).reshape(-1,3,3)
    cross = np.cross(p[:,1]-p[:,0],p[:,2]-p[:,0])
    assert np.all(np.linalg.norm(cross,axis=1)>1e-12),mat
    n = np.broadcast_to(unit(cross)[:,None] if normals is None else normals,p.shape)
    rows = np.concatenate((p,n),axis=2)
    flip = (cross*n.sum(1)).sum(1)<0
    rows[flip] = rows[flip,::-1]
    parts[mat].append(rows)


def quad(mat,a,b,c,d,normal):
    faces(mat,[a,b,c,a,c,d],normal)


def box(mat,ctr,size):
    for i,axis in enumerate([X,Y,Z]):
        u,v = np.eye(3)[i-2]*size[i-2]/2,np.eye(3)[i-1]*size[i-1]/2
        for sign in (-1,1):
            c = ctr+axis*sign*size[i]/2
            quad(mat,c-u-v,c+u-v,c+u+v,c-u+v,axis*sign)


def grid(mat,p,n):
    a = np.arange(p.shape[0]*p.shape[1]).reshape(p.shape[:2])[:-1,:-1].ravel()
    b = a+p.shape[1]
    ids = np.stack([a,b,b+1,a,b+1,a+1],axis=1)
    faces(mat,p.reshape(-1,3)[ids],np.broadcast_to(n,p.shape).reshape(-1,3)[ids].reshape(-1,3,3))


def tube(mat,path,r,k=10,caps=True):
    path = np.array(path,float)
    axis = unit(np.gradient(path,axis=0))
    ref = np.eye(3)[np.argmin(np.max(abs(axis),axis=0))]
    u = unit(np.cross(axis,ref))
    v = np.cross(axis,u)
    t = np.linspace(0,math.tau,k+1)[None,:,None]
    n = u[:,None]*np.cos(t)+v[:,None]*np.sin(t)
    p = path[:,None]+n*r
    grid(mat,p,n)
    if caps:
        for i,s in [(0,-1),(-1,1)]:
            faces(mat,np.stack([np.tile(path[i],(k,1)),p[i,:-1],p[i,1:]],1),s*axis[i])


def rod(mat,a,b,r,k=10):
    tube(mat,[a,b],r,k)


def rail(mat,a,u,v,span,reach,r=.019):
    """Sweep a U-shaped grab from first fixing to second with tangent elbows."""
    d = min(reach*.56,span*.36,.083)
    path = [a]
    for t in np.linspace(0,math.pi/2,8):
        path.append(a+u*d*(1-math.cos(t))+v*(reach-d+d*math.sin(t)))
    path += [a+span*u+(q-a)-2*u*((q-a)@u) for q in reversed(path.copy())]
    tube(mat,path,r)


def wheels():
    rod('Iron',-.995*Z,.995*Z,.079,16)
    t = np.linspace(0,math.tau,49)
    n = np.outer(np.cos(t),X)+np.outer(np.sin(t),Y)
    for sign in (-1,1):
        axis = Z*sign
        # Revolve a continuous section with inner flange, tapered running band,
        # light outer rim, dished wheel disc and hub. The tread touches y=0.
        profile = [
            (.668,.077),(.668,.175),(.703,.191),(.722,.385),(.688,.45),
            (.688,.567),(.703,.576),(.716,.576),(.735,.55),(.837,.55),
            (.844,.542),(.844,.492),(.828,.486),(.822,.434),(.781,.39),
            (.784,.239),(.82,.171),(.899,.15),(.899,.079)]
        for i,((z,r),(zz,rr)) in enumerate(zip(profile,profile[1:])):
            mat = 'Tread' if 5<=i<=9 else 'Tyre' if i in (10,11) else 'Ruby'
            direction = unit((zz-z)*n-(rr-r)*axis)
            grid(mat,np.array([n*r+axis*z,n*rr+axis*zz]),direction)
        for t in np.arange(6)*math.pi/3:
            at = (.303*math.cos(t))*X+(.303*math.sin(t))*Y
            rod('Soot',at+axis*.78,at+axis*.79,.036,10)


def bogie():
    box('Frame',(0,.301,0),(.49,.178,2.05))
    rod('Iron',(0,.39,0),(0,.64,0),.289,20)
    for x in (-1.88,-.75,.75,1.88):
        box('Frame',(x,.147,0),(.085,.129,2.08))
    for sign in (-1,1):
        z = sign*1.036
        box('Frame',(0,.306,z),(3.86,.152,.175))
        box('Iron',(0,.386,z),(3.91,.026,.207))
        box('Frame',(0,-.196,z),(3.79,.084,.093))
        for x in (-1.5,0,1.5):
            box('Frame',(x,0,z),(.322,.342,.248))
            box('Iron',(x,.02,z+sign*.136),(.28,.266,.035))
            rod('Frame',[x,0,z+sign*.129],[x,0,z+sign*.18],.099,16)
            for u in (-1,1):
                box('Frame',(x+u*.195,.051,z),(.066,.453,.139))
                box('Iron',(x+u*.195,.051,z+sign*.072),(.034,.457,.019))
                for v in (-1,1):
                    a = [x+u*.102,.019+v*.097,z+sign*.15]
                    rod('Bolt',a,a+sign*Z*.02,.014,6)
            for u in (-1,1):
                box('Iron',(x+.526*u,-.103,sign*.77),(.068,.237,.129))
        for x in (-.75,.75):
            for y in (-.125,.211):
                box('Iron',(x,y,z),(.857,.051,.172))
            for u in (-.232,0,.232):
                t = np.linspace(0,math.tau*4.25,44)
                p = np.column_stack((x+u+.078*np.cos(t),np.linspace(-.10,.19,len(t)),z+.078*np.sin(t)))
                tube('Iron',p,.021,7)
            for u in (-1,1):
                box('Frame',(x+u*.42,.046,z),(.076,.326,.168))


def coal():
    rng = np.random.default_rng(3461)
    x,z = np.meshgrid(np.linspace(.37,5.04,55),np.linspace(-1.398,1.398,35))
    h = np.interp(x,[.37,1.28,2.52,3.98,4.52,5.04],[3.77,3.98,4.43,4.44,4.12,3.75])
    y = h-.64*(abs(z)/1.4)**3+rng.uniform(-.067,.067,x.shape)
    p = np.stack([x,y,z],axis=2)
    p[1:-1,1:-1,::2] += rng.uniform(-.024,.024,(33,53,2))
    ids = np.arange(x.size).reshape(x.shape)[:-1,:-1].ravel()
    q = np.stack([ids,ids+55,ids+56,ids,ids+56,ids+1],axis=1)
    tri = p.reshape(-1,3)[q].reshape(-1,3,3)
    dust = rng.random(len(tri))<.24
    faces('Coal',tri[~dust])
    faces('CoalDust',tri[dust])


def shell():
    box('Tank',(-.045,2.33,0),(10.75,1.982,3.078))
    box('Tank',(-2.66,3.468,0),(5.43,.298,3.076))
    box('Lip',(-2.672,3.625,0),(5.47,.034,3.104))
    box('Soot',(2.602,3.352,0),(5.055,.084,2.866))
    for side in (-1,1):
        z = side*1.54
        # The raised forward bunker falls to the low tank roof in one sloping bay.
        for x0,x1,y0,y1 in [(-.205,.604,3.618,3.902),(.604,5.32,3.902,3.902)]:
            for depth in (0.,.132):
                v = z-side*depth
                quad('Tank',[x0,3.319,v],[x1,3.319,v],[x1,y1,v],[x0,y0,v],Z*side*(1 if depth==0 else -1))
            quad('Lip',[x0,y0,z],[x1,y1,z],[x1,y1,z-side*.132],[x0,y0,z-side*.132],unit(np.array([y0-y1,x1-x0,0])))
            rod('Lip',[x0,y0,z],[x1,y1,z],.024)
        box('Lip',(-.043,1.375,z), (10.75,.071,.032))
        for x in (-5.355,5.284):
            box('Lip',(x,2.47,z),(.06,2.214,.025))
            for y in np.arange(1.48,3.58,.202):
                rod('Iron',[x,y,z],[x,y,z+side*.027],.014,6)
        for y in (1.39,):
            for x in np.linspace(-5.264,5.167,40):
                rod('Iron',[x,y,z],[x,y,z+side*.022],.015,6)
        box('Beam',(0,1.194,side*1.404),(11.28,.232,.26))
        for y in (1.076,1.322):
            box('Ruby',(0,y,side*1.409),(11.28,.036,.334))
        box('Frame',(0,1.201,side*.365),(11.1,.22,.134))
        for x in (-4.65,-3.69,-2.73,-1.77,-.81,.15,1.11,2.07,3.03,3.99,4.95):
            for h in (1.132,1.262):
                rod('Beam',[x,h,side*1.531],[x,h,side*1.551],.019,8)
        rail('Iron',np.array([5.279,1.53,z]),Y,side*Z,1.67,.066)
        rail('Iron',np.array([-5.13,3.634,side*1.101]),X,Y,.581,.129)
        rail('Iron',np.array([-.785,3.637,side*1.101]),X,Y,.498,.121)
        for end in (-1,1):
            rail('Iron',np.array([end*5.485,1.072,side*1.36]),-end*X,-Y,.44,.487,.027)
            box('Tread',(end*5.265,.584,side*1.36),(.444,.046,.263))
            box('Tread',(end*5.265,.823,side*1.36),(.442,.044,.21))
    box('Tank',(5.26,3.605,0),(.123,.592,2.96))
    box('Tank',(.125,3.575,0),(.16,.466,2.91))
    box('Soot',(.312,3.591,0),(.313,.376,2.833))
    box('Lip',(5.339,2.135,0),(.038,1.4,1.33))
    box('Soot',(5.367,2.106,0),(.03,1.09,1.101))
    for h in np.arange(1.696,2.6,.201):
        box('Frame',(5.391,h,0),(.042,.18,1.065))
    # Water filler, hinged lid and aft handbrake wheel.
    for y0,y1,r,mat in [(3.639,3.715,.472,'Tank'),(3.715,3.748,.502,'Iron'),(3.748,3.794,.455,'Lip')]:
        rod(mat,[-3.997,y0,0],[-3.997,y1,0],r,32)
    rail('Iron',np.array([-3.997,3.79,-.116]),Z,Y,.232,.087)
    box('Iron',(-4.443,3.769,0),(.097,.058,.247))
    rod('Iron',[-5.19,3.628,-.795],[-5.19,4.121,-.795],.032)
    c = np.array([-5.19,4.119,-.795])
    t = np.linspace(0,math.tau,33)
    tube('Iron',c+.215*(np.outer(np.cos(t),X)+np.outer(np.sin(t),Z)),.019,8,False)
    for d in (X,Z):
        rod('Frame',c-.215*d,c+.215*d,.014)
    for z in (.411,.907):
        a = np.array([-5.414,1.446,z])
        rail('Lip',a,Y,-X,2.118,.22,.025)
        t = np.linspace(0,math.pi/2,9)
        tube('Lip',[a-.22*X+1.875*Y,*[a-.22*X+2.457*Y+.132*(X*(1-math.cos(q))+Y*math.sin(q)) for q in t],
                    [-5.131,4.035,z],[-5.131,3.632,z]],.024)
    for y in np.arange(1.587,3.889,.25):
        rod('Iron',[-5.635,y,.411],[-5.635,y,.907],.021)
    for x in (-5.46,5.46):
        box('Beam',(x,1.195,0),(.339,.285,3.178))
        box('Frame',(x,.944,0),(.309,.26,.613))
    box('Frame',(0,1.235,0),(11.27,.17,2.814))
    box('Iron',(.108,.898,0),(1.205,.487,.931))
    rod('Frame',[-.463,.859,.638],[.716,.859,.638],.191,20)
    # Continuous train pipe with two angle cocks. The scene drives flexible
    # hoses against the neighbour; the standalone GLB shows both ends parked.
    tube('Iron',[[-5.614,.938,.47],[-5.222,1.169,.47],[-.612,1.169,.47],
                 [.698,1.169,-.47],[5.222,1.169,-.47],[5.614,.938,-.47]],.033)
    for s in (-1,1):
        a = np.array([s*5.606,.938,-s*.47])
        rod('Brass',a,a+s*X*.097,.052)
        rod('Iron',a-.012*Y,a+.086*Y,.021)
        box('Ruby',a+.091*Y+.047*Z,(.031,.021,.131))
        box('Frame',(s*5.65,.915,0),(.245,.148,.207))
        box('Iron',(s*5.74,.918,0),(.12,.214,.293))
    coal()


def document():
    d = dict(asset=dict(version='2.0',generator='JHRail QJ 3461'),scene=0,
             scenes=[dict(nodes=[0],name='QJTender')],buffers=[{}],accessors=[],
             bufferViews=[],nodes=[],materials=[],meshes=[])
    chunks = []
    for name,(color,rough,metal) in COLOURS.items():
        rgb = np.frombuffer(bytes.fromhex(color),np.uint8)/255.
        rgb = np.where(rgb<.04045,rgb/12.92,((rgb+.055)/1.055)**2.4)
        d['materials'].append(dict(name=name,pbrMetallicRoughness=dict(
            baseColorFactor=rgb.tolist()+[1],metallicFactor=metal,roughnessFactor=rough)))

    def attr(a):
        i = len(chunks)
        d['accessors'].append(dict(bufferView=i,componentType=5126,count=len(a),type='VEC3',
                                   min=a.min(0).tolist(),max=a.max(0).tolist()))
        d['bufferViews'].append(dict(buffer=0,target=34962,byteStride=12))
        chunks.append(a.tobytes())
        return i

    def flush():
        primitives = []
        for mat, groups in parts.items():
            a = np.concatenate(groups).astype('<f4')
            p,n = a[:,:,:3],a[:,:,3:]
            cross = np.cross(p[:,1]-p[:,0],p[:,2]-p[:,0])
            assert np.allclose(np.linalg.norm(n,axis=2),1,atol=2e-5)
            assert np.all((cross*n.mean(1)).sum(1)>0),mat
            attrs = dict(POSITION=attr(p.reshape(-1,3)),NORMAL=attr(n.reshape(-1,3)))
            primitives.append(dict(mode=4,material=list(COLOURS).index(mat),attributes=attrs))
        parts.clear()
        d['meshes'].append(dict(primitives=primitives))
        return len(d['meshes'])-1

    def node(parent,name,x=0,y=0,z=0,**kw):
        i = len(d['nodes'])
        d['nodes'].append(dict(name=name,translation=[x,y,z],**kw))
        if parent is not None:
            d['nodes'][parent].setdefault('children',[]).append(i)
        return i

    root = node(None,'Tender3461',rotation=[0,math.sqrt(.5),0,math.sqrt(.5)],
                extras=dict(lod=False,rig=dict(supports=[
                    dict(x=3.18,node='bogey_A',axles=3),dict(x=-2.87,node='bogey_B',axles=3)])))
    shell()
    node(root,'Bunker',mesh=flush())
    for s in (-1,1):
        t = np.linspace(0,1,16)
        p = np.column_stack((s*(5.68+.106*t+.022*np.sin(math.pi*t)),
                             .938-.589*t,-s*(.47-.14*t)))
        tube('Rubber',p,.029)
        rod('Brass',p[-3],p[-1],.047)
    node(root,'ParkedHoses',mesh=flush())
    bogie()
    truck = flush()
    wheels()
    axle = flush()
    for tag,x in [('A',3.18),('B',-2.87)]:
        pivot = node(root,'bogey_'+tag,x,RADIUS)
        node(pivot,'Frame'+tag,mesh=truck)
        for i,u in enumerate([1.5,0,-1.5]):
            w = node(pivot,'wheel_'+tag+str(i),u,extras=dict(roll_axis='z',roll_radius=RADIUS))
            node(w,'Wheelset'+tag+str(i),mesh=axle)
    return d,chunks

PACK = r"""
extends SceneTree

const CONTROL = '''
extends Node3D
var hoses := {}
func _ready() -> void:
    for s in [-1,1]:
        var hose = preload("res://assets/yz22_rebuilt/train_pipe.gd").new()
        hose.setup(s)
        hose.position.z = s*(5.68-11.82)
        add_child(hose)
        hoses[s] = hose

func link_end(s:int, other:Node3D, half:=0.) -> void:
    if hoses.has(s):
        hoses[s].target = other
        hoses[s].offset = half
'''

func own(host:Node, n:Node) -> void:
    for child in n.get_children():
        child.owner = host
        own(host,child)

func _initialize() -> void:
    var doc := GLTFDocument.new()
    var state := GLTFState.new()
    assert(doc.append_from_file(OS.get_cmdline_user_args()[0],state)==OK)
    var scene := doc.generate_scene(state)
    scene.name = "QJTender"
    var control := GDScript.new()
    control.source_code = CONTROL
    assert(control.reload()==OK)
    scene.set_script(control)
    scene.set_meta("half",5.8)
    scene.find_child("ParkedHoses",true,false).free()
    var triangles := 0
    var wheels := scene.find_children("wheel_*","Node3D",true,false)
    assert(wheels.size()==6)
    for wheel in wheels:
        wheel.set_meta("roll_axis","z")
        wheel.set_meta("roll_radius",.55)
    for mi:MeshInstance3D in scene.find_children("*","MeshInstance3D",true,false):
        triangles += mi.mesh.get_faces().size()/3
        mi.set_meta("lod_level",0)
        for i in mi.mesh.get_surface_count():
            mi.mesh.surface_get_material(i).set_meta("jhrail_no_vehicle_bump",true)
    own(scene,scene)
    var packed := PackedScene.new()
    assert(packed.pack(scene)==OK)
    assert(ResourceSaver.save(packed,"res://plugins/vehicles/qj/tender.scn",ResourceSaver.FLAG_COMPRESS)==OK)
    scene.free()
    print("QJ 3461 tender: ",triangles," tris, 6 axles.")
    quit()
"""

if __name__ == '__main__':
    scratch = Path(sys.argv[1]).resolve()
    glb = scratch / 'GLB' / 'proc-vehicle-cr-qj-tender.glb'
    glb.parent.mkdir(parents=True,exist_ok=True)
    data,blocks = document()
    write(glb,data,blocks)
    assert read(glb)==(data,blocks)
    job = scratch/'pack_tender.gd'
    job.write_text(PACK,encoding='utf-8')
    subprocess.run([ROOT/'godot_console.exe','--headless','--path',ROOT,'--log-file',scratch/'pack_tender.log',
                    '--script',job,'--quit-after','20','--',glb],check=True)
    assert 'QJ 3461 tender:' in (scratch/'pack_tender.log').read_text(encoding='utf-8')



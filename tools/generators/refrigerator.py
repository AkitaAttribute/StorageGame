"""Reproducible high-detail refrigerator. PBR/glTF, Y up, metres.

Identical geometry, materials, textures and output to the approved
six-view / turntable renderer; only VTK preview operations are excluded.
Run tools/generate_assets.py for deterministic CI generation.
"""
import os, math, hashlib
from pathlib import Path
import numpy as np, trimesh as t
from PIL import Image, ImageDraw, ImageFont
from trimesh.visual.material import PBRMaterial
from trimesh.visual.texture import TextureVisuals


rng=np.random.default_rng(42); n=1024
v=np.clip(195+rng.normal(0,2,(n,n))+rng.normal(0,5,(n,1)),0,255).astype('uint8'); steel=Image.fromarray(np.stack([v,np.minimum(v.astype(int)+2,255).astype('uint8'),np.minimum(v.astype(int)+5,255).astype('uint8')],-1))
label=Image.new('RGB',(512,256),(25,33,38)); d=ImageDraw.Draw(label); d.text((25,20),'NORD / COOL',fill=(180,190,195)); d.text((40,85),'  37 F       0 F',fill=(126,231,255),stroke_width=1); d.text((40,175),'ICE     WATER     LOCK',fill=(180,190,195))
M={'steel':((.78,.79,.81),.72,.34,steel),'side':((.24,.27,.30),.25,.55,None),'black':((.035,.04,.045),.05,.65,None),'chrome':((.76,.79,.82),.8,.23,None),'rubber':((.07,.075,.08),0,.85,None),'back':((.48,.49,.50),.55,.55,None),'copper':((.65,.30,.12),.65,.38,None),'screen':((1,1,1),.05,.42,label),'light':((.32,.8,.95),0,.35,None),'white':((.8,.83,.85),.05,.5,None)}

scene=t.Scene()
def add(name,m,mat):
 c,metal,rough,im=M[mat]; uv=np.column_stack(((m.vertices[:,0]+m.vertices[:,1])/.92+.5,m.vertices[:,2]/1.85));
 if mat=='screen':
  uv=np.column_stack(((m.vertices[:,0]-m.vertices[:,0].min())/max(np.ptp(m.vertices[:,0]),1e-8),(m.vertices[:,2]-m.vertices[:,2].min())/max(np.ptp(m.vertices[:,2]),1e-8)))
 m.visual=TextureVisuals(uv=uv,material=PBRMaterial(name=mat,baseColorFactor=[1,1,1,1] if im else [*c,1],baseColorTexture=im,metallicFactor=metal,roughnessFactor=rough));scene.add_geometry(m,node_name=name,geom_name=name)
def box(name,center,size,mat,r=.008):
 r=min(r,min(size)*.45);s=t.creation.icosphere(subdivisions=2,radius=r).vertices;pts=np.concatenate([s+np.array([i,j,k])*(np.array(size)/2-r) for i in [-1,1] for j in [-1,1] for k in [-1,1]]);m=t.convex.convex_hull(pts);m.apply_translation(center);add(name,m,mat)
def rod(name,a,b,r,mat):add(name,t.creation.cylinder(radius=r,segment=[a,b],sections=24),mat)
box('cabinet',(0,0,.95),(.92,.72,1.8),'side',.025)
for x in [-.231,.231]:
 box('gasket'+str(x),(x,-.365,1.25),(.445,.035,1.15),'rubber');box('door'+str(x),(x,-.411,1.25),(.448,.095,1.15),'steel',.018);hx=x+(.155 if x<0 else -.155);rod('handle'+str(x),(hx,-.51,.84),(hx,-.51,1.65),.014,'chrome')
 for z in [.87,1.62]:rod('mount'+str(x)+str(z),(hx,-.45,z),(hx,-.51,z),.012,'chrome')
 for z in [.71,1.78]:box('hinge'+str(x)+str(z),(x*1.7,-.35,z),(.075,.09,.035),'black')
box('drawer gasket',(0,-.365,.36),(.89,.035,.57),'rubber');box('freezer',(0,-.411,.36),(.90,.095,.57),'steel',.018);rod('freezer handle',(-.34,-.51,.55),(.34,-.51,.55),.014,'chrome')
for x in [-.32,.32]:rod('drawer mount'+str(x),(x,-.45,.55),(x,-.51,.55),.012,'chrome')
box('dispenser surround',(-.26,-.465,1.34),(.25,.02,.38),'black',.015);box('dispenser inset',(-.26,-.479,1.25),(.21,.008,.17),'side');box('drip tray',(-.26,-.49,1.16),(.21,.05,.018),'chrome');box('water paddle',(-.26,-.49,1.26),(.08,.015,.10),'black');box('display',(-.26,-.48,1.47),(.21,.008,.105),'screen')
for i in range(8):box('tray slot'+str(i),(-.35+i*.025,-.515,1.17),(.009,.018,.004),'black')
box('badge',(.29,-.463,1.72),(.12,.008,.025),'chrome');box('kickplate',(0,-.34,.065),(.85,.07,.08),'black')
for i in range(18):box('kick vent'+str(i),(-.38+i*.044,-.38,.065),(.025,.006,.035),'side')
box('rear service panel',(0,.365,.96),(.84,.025,1.69),'back')
for i in range(24):box('rear vent'+str(i),(0,.382,.19+i*.018),(.61,.008,.008),'black',.002)
for i in range(10):rod('condenser'+str(i),(-.34,.395,.78+i*.09),(.34,.395,.78+i*.09),.006,'black')
for i in range(9):rod('return'+str(i),((.34 if i%2==0 else -.34),.395,.78+i*.09),((.34 if i%2==0 else -.34),.395,.87+i*.09),.006,'copper')
for x in [-.34,.34]:
 for y in [-.25,.25]:box('foot'+str(x)+str(y),(x,y,.025),(.085,.085,.05),'black')
for x in [-.39,.39]:
 for z in [.2,.7,1.2,1.7]:rod('screw'+str(x)+str(z),(x,.375,z),(x,.39,z),.007,'chrome')
for x in [-.31,.31]:box('bottom rail'+str(x),(x,0,.055),(.06,.63,.025),'back')
# glTF uses Y-up, front +Z; same coordinate convention as VRM.
scene.apply_transform(t.transformations.rotation_matrix(-math.pi/2,[1,0,0]));
out = Path(__file__).resolve().parents[2] / 'assets' / 'generated_refrigerator.glb'
out.parent.mkdir(parents=True, exist_ok=True)
scene.export(out)
loaded = t.load(out)
assert len(loaded.geometry) == len(scene.geometry) == 111
assert abs((loaded.bounds[1] - loaded.bounds[0])[1] - 1.85) < 0.02
print('REFRIGERATOR_MODEL_PASS', len(loaded.geometry), out.stat().st_size, hashlib.sha256(out.read_bytes()).hexdigest())

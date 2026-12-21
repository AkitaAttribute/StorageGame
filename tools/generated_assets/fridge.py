import numpy as np, trimesh as t, os, math
from PIL import Image
from trimesh.visual.material import PBRMaterial
from trimesh.visual.texture import TextureVisuals
os.chdir(os.path.dirname(os.path.abspath(__file__)))
rng=np.random.default_rng(12); n=2048
noise=rng.normal(0,2,(n,n))+rng.normal(0,4,(n,1)); base=np.clip(173+noise,0,255).astype('uint8'); img=Image.fromarray(np.stack([base,np.clip(base.astype(int)+3,0,255).astype('uint8'),np.clip(base.astype(int)+6,0,255).astype('uint8')],-1)); img.save('brushed_steel.png')
materials={ 'steel':((.69,.71,.73),.85,.29), 'side':((.23,.25,.27),.55,.48),'black':((.035,.04,.045),.1,.55),'chrome':((.82,.84,.86),.95,.18),'rubber':((.07,.075,.08),0,.85),'back':((.40,.42,.43),.65,.55),'copper':((.63,.29,.12),.8,.35),'display':((.035,.17,.23),.35,.22),'light':((.35,.82,.95),0,.3)}
scene=t.Scene()
def add(name,m,mat):
 c,metal,rough=materials[mat]; uv=np.column_stack(((m.vertices[:,0]+m.vertices[:,1])/.95,m.vertices[:,2]/1.85)); m.visual=TextureVisuals(uv=uv,material=PBRMaterial(name=mat,baseColorFactor=[*c,1] if mat!='steel' else [1,1,1,1],baseColorTexture=img if mat=='steel' else None,metallicFactor=metal,roughnessFactor=rough)); scene.add_geometry(m,node_name=name,geom_name=name)

def box(name,center,size,mat,r=.008):
 # rounded cuboid via convex hull of sampled corner spheres
 r=min(r,min(size)*.45); sph=t.creation.icosphere(subdivisions=2,radius=r).vertices; pts=np.concatenate([sph+np.array([i,j,k])*(np.array(size)/2-r) for i in [-1,1] for j in [-1,1] for k in [-1,1]]); m=t.convex.convex_hull(pts);m.apply_translation(center);add(name,m,mat)
def rod(name,a,b,r,mat):
 m=t.creation.cylinder(radius=r,segment=[a,b],sections=24);add(name,m,mat)
box('cabinet',(0,0,.94),(.91,.70,1.79),'side',.025)
for x in [-.231,.231]:
 box('door gasket '+str(x),(x,-.354,1.245),(.445,.035,1.16),'rubber');box('upper door '+str(x),(x,-.40,1.245),(.447,.095,1.16),'steel',.019)
 hx=x+(.16 if x<0 else -.16);rod('vertical handle '+str(x),(hx,-.50,.84),(hx,-.50,1.64),.015,'chrome');
 for z in [.87,1.61]:rod('handle mount '+str(x)+str(z),(hx,-.44,z),(hx,-.50,z),.012,'chrome')
box('freezer gasket',(0,-.354,.365),(.89,.035,.57),'rubber');box('freezer drawer',(0,-.40,.365),(.90,.095,.57),'steel',.018);rod('freezer handle',(-.34,-.50,.55),(.34,-.50,.55),.015,'chrome')
for x in [-.32,.32]:rod('drawer mount'+str(x),(x,-.44,.55),(x,-.50,.55),.012,'chrome')
box('control panel',(-.28,-.452,1.49),(.18,.012,.14),'black');box('screen',(-.28,-.46,1.51),(.135,.006,.055),'display');
for i in range(5):box('indicator'+str(i),(-.33+i*.025,-.464,1.455),(.012,.003,.006),'light',.001)
box('kickplate',(0,-.34,.065),(.85,.07,.08),'black');box('rear panel',(0,.355,.96),(.84,.025,1.69),'back')
for i in range(24):box('rear vent'+str(i),(0,.372,.19+i*.018),(.61,.008,.008),'black',.002)
for i in range(9):rod('condenser'+str(i),(-.34,.38,.78+i*.09),(.34,.38,.78+i*.09),.006,'black')
for i in range(8):rod('coil return'+str(i),((.34 if i%2==0 else -.34),.38,.78+i*.09),((.34 if i%2==0 else -.34),.38,.87+i*.09),.006,'copper')
for x in [-.34,.34]:
 for y in [-.25,.25]:box('foot'+str(x)+str(y),(x,y,.025),(.085,.085,.05),'black')
for x in [-.39,.39]:
 for z in [.2,.7,1.2,1.7]:rod('rear screw'+str(x)+str(z),(x,.365,z),(x,.38,z),.007,'chrome')
scene.export('refrigerator.glb')

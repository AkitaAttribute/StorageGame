import numpy as np, trimesh as t, os, math
from PIL import Image,ImageDraw,ImageFont
from trimesh.visual.material import PBRMaterial
from trimesh.visual.texture import TextureVisuals
os.chdir(os.path.dirname(os.path.abspath(__file__)))
scene=t.Scene()
M={'gold':((.78,.49,.16),.9,.26),'bright':((.96,.73,.32),.95,.18),'dark':((.30,.15,.045),.8,.4),'blue':((.025,.10,.22),.75,.24),'ivory':((.94,.88,.72),.05,.45),'ruby':((.45,.025,.055),.35,.2)}
N=2048; rng=np.random.default_rng(7); a=np.clip(rng.normal(0,2,(N,N))+rng.normal(0,2,(N,1)), -12,12); gold=Image.fromarray(np.uint8(np.clip(np.array([198,137,54])[None,None,:]+a[:,:,None],0,255)));gold.save('gold.png')
face=Image.new('RGB',(N,N),(235,224,196));d=ImageDraw.Draw(face); font='/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf'; f=ImageFont.truetype(font,125); small=ImageFont.truetype(font,42)
for i,s in enumerate(['XII','I','II','III','IV','V','VI','VII','VIII','IX','X','XI']):
 a=i*np.pi/6; x=1024+740*np.sin(a);y=1024-740*np.cos(a);d.text((x,y),s,font=f,fill=(34,27,20),anchor='mm')
for i in range(60):
 a=i*np.pi/30; r=920; q=875 if i%5==0 else 897;d.line((1024+r*np.sin(a),1024-r*np.cos(a),1024+q*np.sin(a),1024-q*np.cos(a)),fill=(55,40,22),width=7 if i%5==0 else 3)
d.text((1024,650),'AURELIUS',font=small,fill=(45,32,20),anchor='mm');d.text((1024,1380),'MECHANICAL',font=small,fill=(45,32,20),anchor='mm');face.save('dial.png')
def add(name,m,mat,texture=None):
 c,metal,rough=M[mat];uv=np.column_stack((m.vertices[:,0]/2+.5,m.vertices[:,1]/2+.5));m.visual=TextureVisuals(uv=uv,material=PBRMaterial(name=mat+('_textured' if texture else ''),baseColorFactor=[1,1,1,1] if texture else [*c,1],baseColorTexture=texture,metallicFactor=metal,roughnessFactor=rough));scene.add_geometry(m,node_name=name,geom_name=name)

def disc(name,r,h,z,mat,texture=None):
 m=t.creation.cylinder(radius=r,height=h,sections=128);m.apply_translation([0,0,z]);add(name,m,mat,texture)
def tube(name,pts,r,mat):
 pts=np.asarray(pts); tangent=np.gradient(pts,axis=0);tangent/=np.linalg.norm(tangent,axis=1)[:,None];ref=np.tile([0,0,1.],(len(pts),1));u=np.cross(tangent,ref);bad=np.linalg.norm(u,axis=1)<.01;u[bad]=np.cross(tangent[bad],[1,0,0]);u/=np.linalg.norm(u,axis=1)[:,None];v=np.cross(tangent,u);ang=np.arange(8)*np.pi/4;verts=(pts[:,None,:]+r*(u[:,None,:]*np.cos(ang)[None,:,None]+v[:,None,:]*np.sin(ang)[None,:,None])).reshape(-1,3);fs=[]
 for i in range(len(pts)-1):
  for j in range(8):
   a=i*8+j;b=i*8+(j+1)%8;fs.extend([[a,b,b+8],[a,b+8,a+8]])
 add(name,t.Trimesh(vertices=verts,faces=fs,process=False),mat)
def ring(name,r,z,w,mat):
 a=np.linspace(0,2*np.pi,129);tube(name,np.c_[r*np.cos(a),r*np.sin(a),np.full(len(a),z)],w,mat)
disc('case',1,.24,0,'gold',gold);disc('rear medallion',.91,.035,-.137,'dark');disc('dial',.89,.025,.135,'ivory',face)
for z in [-.13,.14]:
 for r,w in [( .96,.035),(.91,.018)]:ring('bezel',r,z,w,'bright')
for z in [-.085,.085]:ring('case seam',1,z,.012,'dark')
for i in range(96):
 a=i*2*np.pi/96;m=t.creation.icosphere(subdivisions=1,radius=.019);m.apply_translation([.94*np.cos(a),.94*np.sin(a),.166]);add('bead',m,'bright')
# rear guilloche and floral relief
for k in range(8):
 a=np.linspace(0,2*np.pi,401);r=.17+k*.086+.035*np.cos(12*a+k*.65);tube('guilloche',np.c_[r*np.cos(a),r*np.sin(a),np.full(len(a),-.164)],.009,'gold')
for i in range(12):
 a=i*np.pi/6; q=np.linspace(0,2*np.pi,65);x=.65+.19*np.cos(q);y=.10*np.sin(q);tube('leaf',np.c_[x*np.cos(a)-y*np.sin(a),x*np.sin(a)+y*np.cos(a),np.full(len(q),-.177)],.014,'bright')
for r in [.12,.86]:ring('rear border',r,-.17,.017,'bright')
for i in range(8):
 a=i*np.pi/4;q=np.linspace(0,2*np.pi,65);r=.09+.025*np.cos(5*q);tube('rosette',np.c_[r*np.cos(q)+.22*np.cos(a),r*np.sin(q)+.22*np.sin(a),np.full(len(q),-.18)],.009,'bright')
# hands at 10:08, sculpted blue steel
for name,angle,length,width in [('hour',-np.pi/3,.48,.055),('minute',np.pi*8/30,.72,.035),('second',np.pi*.9,.78,.012)]:
 a=np.array([np.sin(angle),np.cos(angle)]);b=np.array([a[1],-a[0]]);pts=np.array([-a*.12,b*width,a*length*.72+b*width*.55,a*length,a*length*.72-b*width*.55,-b*width]);verts=np.vstack([np.c_[pts,np.full(6,.17)],np.c_[pts,np.full(6,.185)]]);m=t.convex.convex_hull(verts);add(name,m,'blue' if name!='second' else 'gold')
disc('hand pin',.045,.025,.19,'bright');disc('ruby pin',.022,.012,.207,'ruby')
# winding crown and bow
for y,r,h in [(1.04,.09,.15),(1.16,.13,.12)]:
 m=t.creation.cylinder(radius=r,height=h,sections=64);m.apply_transform(t.transformations.rotation_matrix(np.pi/2,[1,0,0]));m.apply_translation([0,y,0]);add('crown',m,'gold')
for i in range(32):
 a=i*np.pi/16;tube('crown flute',[[.13*np.cos(a),1.11,.13*np.sin(a)],[.13*np.cos(a),1.21,.13*np.sin(a)]],.009,'bright')
a=np.linspace(0,2*np.pi,129);tube('bow',np.c_[.19*np.cos(a),1.35+.16*np.sin(a),np.zeros(len(a))],.035,'bright')
scene.export('pocket_watch.glb')

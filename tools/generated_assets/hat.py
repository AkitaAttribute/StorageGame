import os, numpy as np, trimesh as tm, json
from PIL import Image, ImageDraw
from scipy.interpolate import CubicSpline
from scipy.ndimage import gaussian_filter
from trimesh.visual.texture import TextureVisuals
from trimesh.visual.material import PBRMaterial
os.chdir(os.path.dirname(os.path.abspath(__file__)))
N=1024; rng=np.random.default_rng(7); y,x=np.mgrid[:N,:N]; u=x/N; v=1-y/N
# Interlocking yarn loops, staggered rows, with fine twisted fibers.
def fabric(cols,rows,face=False,red=False):
 a=u*cols; b=v*rows; a+=.5*(np.floor(b)%2); X=a%1-.5; Y=b%1-.5
 d1=np.sqrt(((X-.20*np.sin(Y*4))/ .24)**2+(Y/.52)**2); d2=np.sqrt(((X+.20*np.sin(Y*4))/.24)**2+(Y/.52)**2)
 h=np.exp(-((d1-0.65)/.32)**2)+np.exp(-((d2-.65)/.32)**2); h=np.clip(h,0,1.5); h+=.09*np.sin(a*43+b*17)+.055*rng.normal(size=h.shape)
 mask=np.zeros((N,N),bool)
 if face:
  im=Image.new('L',(N,N)); d=ImageDraw.Draw(im)
  def poly(p):d.polygon([(int((.25+i)*N),int((1-j)*N)) for i,j in p],fill=255)
  for s in [-1,1]:poly([(s*.025,.40),(s*.135,.46),(s*.105,.33),(s*.045,.34)])
  poly([(-.15,.29),(-.09,.25),(-.06,.27),(-.025,.23),(.02,.26),(.055,.23),(.09,.27),(.15,.30),(.11,.19),(.05,.17),(.015,.20),(-.03,.17),(-.08,.20),(-.12,.22)])
  # Quantize the motif to actual stitch cells, not a smooth decal.
  xx=np.clip(((np.floor(a)+.5-.5*(np.floor(b)%2))/cols*N).astype(int),0,N-1); yy=np.clip(((1-(np.floor(b)+.5)/rows)*N).astype(int),0,N-1); mask=np.asarray(im)[yy,xx]>0
  mask|=(v<.075)
 if red:mask[:]=True
 base=np.where(mask[:,:,None],np.array([156,15,39]),np.array([68,25,113])); shade=.55+.40*h
 rgb=np.uint8(np.clip(base*shade[:,:,None]+rng.normal(0,2,(N,N,1)),0,255)); dy,dx=np.gradient(gaussian_filter(h,1)); normal=np.stack([-dx*4,dy*4,np.ones_like(h)],-1);normal/=np.linalg.norm(normal,axis=-1,keepdims=True)
 return Image.fromarray(rgb),Image.fromarray(np.uint8((normal*.5+.5)*255))
textures={k:fabric(*p) for k,p in {'crown':(112,105,True),'brim':(190,42),'binding':(190,12,False,True),'lining':(112,65)}.items()}
for k,(im,n) in textures.items():im.save(k+'.png');n.save(k+'_normal.png')
scene=tm.Scene()
def add(name,g,key,reverse=False):
 m,n=g.shape[:2]; f=[]
 for i in range(m-1):
  for j in range(n-1):
   k=i*n+j;f.extend([(k,k+1,k+n),(k+1,k+n+1,k+n)])
 f=np.array(f);f=f[:,::-1] if reverse else f; uv=np.array([(j/(n-1),i/(m-1)) for i in range(m) for j in range(n)])
 mesh=tm.Trimesh(g.reshape(-1,3),f,process=False);im,norm=textures[key];mesh.visual=TextureVisuals(uv=uv,material=PBRMaterial(name=key,baseColorTexture=im,normalTexture=norm,metallicFactor=0,roughnessFactor=.97,doubleSided=True));scene.add_geometry(mesh,geom_name=name,node_name=name)

a=np.linspace(0,2*np.pi,129); ca=np.cos(a);sa=np.sin(a)
# Centerline curls over and back inward; continuous tapered swept fabric.
t=np.array([0,.18,.36,.53,.67,.78,.88,.95,1]); cx=CubicSpline(t,[0,.005,.025,.065,.13,.19,.21,.185,.155]);cy=CubicSpline(t,[.015,.10,.18,.25,.30,.295,.25,.225,.25]);rad=CubicSpline(t,[.119,.108,.086,.059,.037,.025,.015,.009,.0025]);
def crown(q,inside=False):
 r=max(.001,rad(q)-(.009 if inside else 0)); dx=cx(q,1);dy=cy(q,1);l=np.hypot(dx,dy); nx=dy/l;ny=-dx/l
 if q<.12: nx=1;ny=0
 ripple=1+.018*np.sin(9*a+q*18)+.012*np.cos(5*a-q*11)+.012*np.sin(q*105*2*np.pi)
 return np.stack([cx(q)+nx*r*ca*ripple,cy(q)+ny*r*ca*ripple,1.10*r*sa*ripple],-1)
add('crocheted_crown',np.array([crown(q) for q in np.linspace(0,1,121)]),'crown',True)
add('inner_crown',np.array([crown(q,True) for q in np.linspace(0,.94,81)]),'lining')
def brim(s,lower=False):
 r=.119+.15*s; wave=s**1.7*(.025*np.sin(7*a+.3)+.013*np.sin(3*a-1)); rr=r*(1+.055*s*np.cos(7*a+.3)); yy=.015-.018*s+.018*np.sin(np.pi*s)+wave-(.012 if lower else 0);return np.stack([rr*ca,yy,rr*1.1*sa],-1)
add('rippled_brim',np.array([brim(s) for s in np.linspace(0,1,48)]),'brim');add('brim_lining',np.array([brim(s,True) for s in np.linspace(0,1,48)]),'brim',True)
edge=brim(1);g=[]
for b in np.linspace(0,np.pi,25):g.append(edge+np.stack([.006*np.sin(b)*ca,np.full_like(a,-.006+.006*np.cos(b)),.006*np.sin(b)*sa],-1))
add('rounded_red_yarn_binding',np.array(g),'binding')
# Rounded inner opening joins lining and brim.
add('inner_hem',np.array([(1-s)*brim(0,True)+s*crown(0,True) for s in np.linspace(0,1,12)]),'lining')
scene.export('witch_hat.glb')

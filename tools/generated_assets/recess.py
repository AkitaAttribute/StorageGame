import os, numpy as np, trimesh as tm
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter, map_coordinates
os.chdir(os.path.dirname(os.path.abspath(__file__)))
s=tm.load('witch_hat.glb',process=False)
for name,g in s.geometry.items():
    if 'crocheted_crown' not in name: continue
    uv=g.visual.uv
    im=np.asarray(Image.open('crown.png').convert('RGB')).astype(float)
    mask=(im[:,:,0]>im[:,:,2]*1.35)
    mask[int(.90*len(mask)):]=False
    dist=distance_transform_edt(mask)-distance_transform_edt(~mask)
    d=map_coordinates(dist,[(1-uv[:,1])*(im.shape[0]-1),uv[:,0]*(im.shape[1]-1)],order=1,mode='nearest')
    t=np.clip((d+3)/15,0,1)
    t=t*t*(3-2*t)
    a=uv[:,0]*2*np.pi
    g.vertices-=np.column_stack([np.cos(a),np.zeros(len(a)),np.sin(a)])*(.006*t[:,None])
    assert sum(t>.9)>100, 'Face must recess the crown geometry'
    dy,dx=np.gradient(-.006*gaussian_filter(mask.astype(float),4))
    n=np.asarray(Image.open('crown_normal.png').convert('RGB')).astype(float)/127.5-1
    n[:,:,0]-=dx*900;n[:,:,1]+=dy*900
    n/=np.maximum(np.linalg.norm(n,axis=2,keepdims=True),1e-8)
    normal=Image.fromarray(np.uint8(np.clip((n+1)*127.5,0,255)))
    normal.save('crown_normal.png')
    g.visual.material.normalTexture=normal
s.export('witch_hat.glb')
z=tm.load('witch_hat.glb')
assert len(z.geometry)==6
print('Recessed face geometry validated',sum(len(g.faces) for g in z.geometry.values()))

import collections, json, math, pathlib, struct, urllib.request
from wardrobe_assets import BASE, add_wardrobe, read
cache=pathlib.Path(".asset-cache");cache.mkdir(exist_ok=True)
data=urllib.request.urlopen(BASE+"Sendagaya_Shino.vrm",timeout=90).read()
n=struct.unpack_from("<I",data,12)[0]
d=json.loads(data[20:20+n]);bin=add_wardrobe(d,data[28+n:],cache)[8:]
for name in ["WardrobeTopHoodie","OriginalSkirt"]:
    node=next(v for v in d["nodes"] if v.get("name")==name)
    prim=d["meshes"][node["mesh"]]["primitives"][0]
    pos=read(d,bin,prim["attributes"]["POSITION"])
    js=read(d,bin,prim["attributes"]["JOINTS_0"]);ws=read(d,bin,prim["attributes"]["WEIGHTS_0"])
    ids=[v[0] for v in read(d,bin,prim["indices"])]
    weld={}; remap={};verts=[]
    for i in set(ids):
        key=tuple(round(x,5) for x in pos[i])
        if key not in weld:weld[key]=len(verts);verts.append(i)
        remap[i]=weld[key]
    edges=collections.Counter()
    for i in range(0,len(ids),3):
        a,b,c=[remap[v] for v in ids[i:i+3]]
        for x,y in [(a,b),(b,c),(c,a)]:
            if x!=y:edges[tuple(sorted((x,y)))]+=1
    adj=collections.defaultdict(set)
    for (a,b),cnt in edges.items():
        if cnt==1:adj[a].add(b);adj[b].add(a)
    seen=set()
    print("TOPOLOGY",name,"vertices",len(verts),"boundary edges",sum(v==1 for v in edges.values()),"nonmanifold",sum(v>2 for v in edges.values()))
    for v in adj:
        if v in seen:continue
        stack=[v];group=[]
        while stack:
            w=stack.pop()
            if w in seen:continue
            seen.add(w);group.append(verts[w]);stack.extend(adj[w]-seen)
        points=[pos[i] for i in group]
        print("BOUNDARY",name,"count",len(group),"bounds",[round(min(v[j] for v in points),4) for j in range(3)],[round(max(v[j] for v in points),4) for j in range(3)])
        if len(group)>6 and max(abs(v[0]) for v in points)<.27 and max(v[1] for v in points)<1.15:
            print("RIM",name,json.dumps([{"p":[round(x,5) for x in pos[i]],"j":js[i],"w":[round(x,5) for x in ws[i]]} for i in sorted(group,key=lambda i:math.atan2(pos[i][2],pos[i][0]))],separators=(",",":")))

# Lower hoodie: list face distributions and connectivity after removing downward-facing caps.
node=next(v for v in d["nodes"] if v.get("name")=="WardrobeTopHoodie")
prim=d["meshes"][node["mesh"]]["primitives"][0]
pos=read(d,bin,prim["attributes"]["POSITION"])
js=read(d,bin,prim["attributes"]["JOINTS_0"]);ws=read(d,bin,prim["attributes"]["WEIGHTS_0"])
ids=[v[0] for v in read(d,bin,prim["indices"])]
human={x["bone"]:x["node"] for x in d["extensions"]["VRM"]["humanoid"]["humanBones"]}
skin=d["skins"][node["skin"]]
hip=skin["joints"].index(human["hips"])
torso={skin["joints"].index(human[k]) for k in ["hips","spine","chest","upperChest","neck"] if k in human}
def geom(tri):
    a,b,c=[pos[k] for k in tri]
    ab=[b[j]-a[j] for j in range(3)];ac=[c[j]-a[j] for j in range(3)]
    n=(ab[1]*ac[2]-ab[2]*ac[1],ab[2]*ac[0]-ab[0]*ac[2],ab[0]*ac[1]-ab[1]*ac[0])
    center=[(a[j]+b[j]+c[j])/3 for j in range(3)]
    length=math.sqrt(sum(k*k for k in n))
    rad=math.hypot(center[0],center[2])
    return center,n[1]/max(length,1e-9),(n[0]*center[0]+n[2]*center[2])/max(length*rad,1e-9),sum(w for k in tri for j,w in zip(js[k],ws[k]) if j in torso)/3
faces=[ids[i:i+3] for i in range(0,len(ids),3)]
info=[geom(t) for t in faces]
low=[(i,c,ny,nr,w) for i,(c,ny,nr,w) in enumerate(info) if c[1]<1.06 and abs(c[0])<.25 and w>.5]
print("LOW_FACES",len(low))
for i,c,ny,nr,w in low:
    if ny<-.25:print("CAP_CANDIDATE",i,*[round(x,4) for x in c],round(ny,3),round(nr,3),round(w,3))
for maxy in [.91,.94,.97,1.0]:
    for ny in [-.15,-.35,-.55,-.75]:
        selected={i for i,c,y,r,w in low if c[1]<maxy and y<ny and r<.55}
        edge=collections.Counter()
        remap={};verts=[];weld={}
        for k in set(ids):
            key=tuple(round(x,5) for x in pos[k])
            if key not in weld:weld[key]=len(verts);verts.append(k)
            remap[k]=weld[key]
        for i,t in enumerate(faces):
            if i in selected:continue
            a,b,c=[remap[v] for v in t]
            for x,y in [(a,b),(b,c),(c,a)]:
                if x!=y:edge[tuple(sorted((x,y)))]+=1
        adj=collections.defaultdict(set)
        for (a,b),cnt in edge.items():
            if cnt==1:adj[a].add(b);adj[b].add(a)
        seen=set();groups=[]
        for v in adj:
            if v in seen:continue
            stack=[v];group=[]
            while stack:
                w=stack.pop()
                if w in seen:continue
                seen.add(w);group.append(verts[w]);stack.extend(adj[w]-seen)
            pts=[pos[i] for i in group]
            if min(v[1] for v in pts)<1.0:groups.append((len(group),[round(min(v[j] for v in pts),3) for j in range(3)],[round(max(v[j] for v in pts),3) for j in range(3)]))
        print("CAP_TEST",maxy,ny,len(selected),groups)

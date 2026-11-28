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


# Dump the compact actual lower hoodie mesh for topology analysis.
node=next(v for v in d["nodes"] if v.get("name")=="WardrobeTopHoodie")
prim=d["meshes"][node["mesh"]]["primitives"][0]
pos=read(d,bin,prim["attributes"]["POSITION"])
js=read(d,bin,prim["attributes"]["JOINTS_0"]);ws=read(d,bin,prim["attributes"]["WEIGHTS_0"])
ids=[v[0] for v in read(d,bin,prim["indices"])]
faces=[ids[i:i+3] for i in range(0,len(ids),3)]
human={x["bone"]:x["node"] for x in d["extensions"]["VRM"]["humanoid"]["humanBones"]}
skin=d["skins"][node["skin"]]
torso={skin["joints"].index(human[k]) for k in ["hips","spine","chest","upperChest","neck"] if k in human}
faces=[(i,t) for i,t in enumerate(faces) if min(pos[k][1] for k in t)<1.04 and max(abs(pos[k][0]) for k in t)<.28 and sum(w for k in t for j,w in zip(js[k],ws[k]) if j in torso)/3>.40]
for i in sorted({k for _,t in faces for k in t}):
    print("HEMV",i,*[round(x,5) for x in pos[i]],*js[i],*[round(x,3) for x in ws[i]])
for i,t in faces:print("HEMF",i,*t)

"""Bake modular garments onto Shino's existing glTF skin at asset-build time."""
import copy
import hashlib
import json
import math
import struct
import urllib.request

BASE = "https://raw.githubusercontent.com/madjin/vrm-samples/e16eb187100149a315ad92c3c9968f1d5baa6c7d/vroid/beta/"
DONORS = {
    "Sendagaya_Shibu.vrm": (17049284, "233c9070f7bc3e13d2e162774dacccf72baaf566"),
    "HairSample_Male.vrm": (18481892, "46e8c583ce5df3b8ee167141b59ba3ad583a2687"),
}
FORMATS = {5120:"b",5121:"B",5122:"h",5123:"H",5125:"I",5126:"f"}
WIDTH = {"SCALAR":1,"VEC2":2,"VEC3":3,"VEC4":4,"MAT4":16}

def source(cache, name):
    size, sha = DONORS[name]
    p = cache / name
    def valid(raw):
        return len(raw)==size and hashlib.sha1(b"blob "+str(len(raw)).encode()+b"\0"+raw).hexdigest()==sha
    if not p.exists() or not valid(p.read_bytes()):
        req=urllib.request.Request(BASE+name,headers={"User-Agent":"StorageGame wardrobe"})
        raw=urllib.request.urlopen(req,timeout=90).read(size+1)
        if not valid(raw):
            raise RuntimeError("Unexpected wardrobe source: "+name)
        p.write_bytes(raw)
    raw=p.read_bytes()
    n=struct.unpack_from("<I",raw,12)[0]
    d=json.loads(raw[20:20+n])
    if d["extensions"]["VRM"]["meta"]["licenseName"] != "CC0":
        raise RuntimeError("Wardrobe donor is not CC0")
    return d,raw[28+n:]

def read(d,buf,idx):
    a=d["accessors"][idx]
    v=d["bufferViews"][a["bufferView"]]
    fmt="<"+FORMATS[a["componentType"]]*WIDTH[a["type"]]
    step=v.get("byteStride",struct.calcsize(fmt))
    off=v.get("byteOffset",0)+a.get("byteOffset",0)
    vals=[struct.unpack_from(fmt,buf,off+i*step) for i in range(a["count"])]
    if a.get("normalized") and a["componentType"] != 5126:
        div={5120:127,5121:255,5122:32767,5123:65535}[a["componentType"]]
        vals=[tuple(max(-1,x/div) for x in row) for row in vals]
    return vals

def body(d):
    return next((i,n) for i,n in enumerate(d["nodes"]) if n.get("name")=="Body" and "skin" in n)

def garment(d,node,category):
    return next(p for p in d["meshes"][node["mesh"]]["primitives"]
                if "_"+category+"_" in d["materials"][p["material"]].get("name",""))

def inverse(m):
    rows=[[m[c*4+r] for c in range(4)]+[float(r==c) for c in range(4)] for r in range(4)]
    for i in range(4):
        p=max(range(i,4),key=lambda j:abs(rows[j][i]))
        rows[i],rows[p]=rows[p],rows[i]
        z=rows[i][i]
        if abs(z)<1e-10: raise RuntimeError("Singular garment bind")
        rows[i]=[x/z for x in rows[i]]
        for j in range(4):
            if j!=i:
                z=rows[j][i]
                rows[j]=[x-z*y for x,y in zip(rows[j],rows[i])]
    return [rows[r][4+c] for c in range(4) for r in range(4)]

def point(m,v):
    return tuple(sum(m[c*4+r]*v[c] for c in range(3))+m[12+r] for r in range(3))

def add_wardrobe(doc, raw_bin, cache):
    buf=bytearray(raw_bin[:doc["buffers"][0]["byteLength"]])
    base_id,base=body(doc)
    target_skin=doc["skins"][base["skin"]]
    target_nodes=target_skin["joints"]
    target_human={x["bone"]:x["node"] for x in doc["extensions"]["VRM"]["humanoid"]["humanBones"]}
    target_joint={node:i for i,node in enumerate(target_nodes)}
    target_bind=read(doc,buf,target_skin["inverseBindMatrices"])
    target_rest=[inverse(m) for m in target_bind]
    def view(data,target=None):
        buf.extend(b"\0"*((-len(buf))%4))
        idx=len(doc["bufferViews"])
        info={"buffer":0,"byteOffset":len(buf),"byteLength":len(data)}
        if target:info["target"]=target
        doc["bufferViews"].append(info)
        buf.extend(data)
        return idx
    def accessor(vals,kind,ctype,target):
        fmt="<"+FORMATS[ctype]*WIDTH[kind]
        i=len(doc["accessors"])
        a={"bufferView":view(b"".join(struct.pack(fmt,*v) for v in vals),target),
           "componentType":ctype,"count":len(vals),"type":kind}
        if kind=="VEC3" and ctype==5126:
            a.update(min=[min(x[j] for x in vals) for j in range(3)],max=[max(x[j] for x in vals) for j in range(3)])
        doc["accessors"].append(a)
        return i
    def material(d,srcbuf,mi,name):
        mat=copy.deepcopy(d["materials"][mi])
        # Use glTF fallback material only; no donor-specific shader extensions.
        mat.pop("extensions",None)
        mat["name"]=name
        def texture(info):
            tex=copy.deepcopy(d["textures"][info["index"]])
            img=copy.deepcopy(d["images"][tex["source"]])
            bv=d["bufferViews"][img["bufferView"]]
            off=bv.get("byteOffset",0)
            img["bufferView"]=view(srcbuf[off:off+bv["byteLength"]])
            tex["source"]=len(doc["images"])
            doc["images"].append(img)
            if "sampler" in tex:
                sampler=copy.deepcopy(d["samplers"][tex["sampler"]])
                tex["sampler"]=len(doc.setdefault("samplers",[]))
                doc["samplers"].append(sampler)
            tex.pop("extensions",None)
            info["index"]=len(doc["textures"])
            doc["textures"].append(tex)
        for key in ["baseColorTexture","metallicRoughnessTexture"]:
            if key in mat.get("pbrMetallicRoughness",{}):texture(mat["pbrMetallicRoughness"][key])
        for key in ["normalTexture","occlusionTexture","emissiveTexture"]:
            if key in mat:texture(mat[key])
        i=len(doc["materials"])
        doc["materials"].append(mat)
        return i
    def add_mesh(name,prim):
        # The donor mesh shares the original Body skin and parent transform.
        # No extra skeleton or duplicate avatar is imported.
        mesh=len(doc["meshes"])
        doc["meshes"].append({"name":name,"primitives":prim if isinstance(prim,list) else [prim]})
        node=copy.deepcopy(base)
        node.pop("children",None)
        node.pop("weights",None)
        node.update(name=name,mesh=mesh)
        idx=len(doc["nodes"])
        doc["nodes"].append(node)
        for parent in doc["nodes"][:idx]:
            if base_id in parent.get("children",[]):
                parent["children"].append(idx)
                break
        else:
            scene=doc["scenes"][doc.get("scene",0)]
            if base_id not in scene["nodes"]:raise RuntimeError("Body parent missing")
            scene["nodes"].append(idx)
    # Same female template: import the alternate uniform textures onto
    # Shino's own original clothing geometry, including her skirt bones.
    d,srcbuf=source(cache,"Sendagaya_Shibu.vrm")
    _,donor=body(d)
    for category,name in [("Tops","WardrobeTopUniform"),("Bottoms","WardrobeBottomUniform")]:
        old=garment(doc,base,category)
        p=copy.deepcopy(old)
        p.pop("targets",None)
        p["material"]=material(d,srcbuf,garment(d,donor,category)["material"],name)
        add_mesh(name,p)
    def smooth(a,b,x):
        t=max(0.,min(1.,(x-a)/(b-a)))
        return t*t*(3.-2.*t)
    hips=target_rest[target_joint[target_human["hips"]]][12:15]
    # Measure only vertices indexed by each clothing primitive, not the
    # shared Body accessor (which also includes hair, shoes and fingers).
    def indexed_triangles(prim):
        pos=read(doc,buf,prim["attributes"]["POSITION"])
        ids=[v[0] for v in read(doc,buf,prim["indices"])]
        return [tuple(pos[k] for k in ids[i:i+3]) for i in range(0,len(ids),3)]
    authored_top=garment(doc,base,"Tops")
    top_tri=indexed_triangles(authored_top)
    ref_attrs=authored_top["attributes"]
    ref_positions=read(doc,buf,ref_attrs["POSITION"])
    ref_joints=read(doc,buf,ref_attrs["JOINTS_0"])
    ref_weights=read(doc,buf,ref_attrs["WEIGHTS_0"])
    ref_indices=[v[0] for v in read(doc,buf,authored_top["indices"])]
    skirt_tri=indexed_triangles(garment(doc,base,"Bottoms"))
    torso_top=[v for tri in top_tri for v in tri if abs(v[0]-hips[0])<.21]
    skirt_pts=[v for tri in skirt_tri for v in tri]
    shirt_hem=min(v[1] for v in torso_top)
    skirt_waist=max(v[1] for v in skirt_pts)
    pants_waist=shirt_hem+.085
    hoodie_hem=skirt_waist-.050
    print("WARDROBE_SEAMS", "shirt_hem",shirt_hem,"skirt_waist",skirt_waist,
          "pants_waist",pants_waist,"hoodie_hem",hoodie_hem)
    if not (.65<shirt_hem<1.15 and .65<skirt_waist<1.15):
        raise RuntimeError("Unexpected original garment seams")
    def cross2(a,b):
        return a[0]*b[1]-a[1]*b[0]
    def section_radius(tris,y,dx,dz):
        # Intersect the horizontal plane with actual cloth triangles, then
        # measure along the requested radial ray. No bounding box inflation.
        direction=(dx,dz)
        far=0.
        for tri in tris:
            if not min(v[1] for v in tri)<=y<=max(v[1] for v in tri):continue
            hits=[]
            for a,b in zip(tri,tri[1:]+tri[:1]):
                if (a[1]<=y<b[1]) or (b[1]<=y<a[1]):
                    t=(y-a[1])/(b[1]-a[1])
                    hits.append((a[0]+t*(b[0]-a[0])-hips[0],a[2]+t*(b[2]-a[2])-hips[2]))
            if len(hits)!=2:continue
            a,b=hits
            edge=(b[0]-a[0],b[1]-a[1])
            den=cross2(direction,edge)
            if abs(den)<1e-9:continue
            radius=cross2(a,edge)/den
            u=cross2(a,direction)/den
            if 0<=u<=1 and 0<radius<.27:far=max(far,radius)
        return far
    # Sample the original shirt itself, including its interpolated skin
    # weights. Its authored relationship to the skirt is the reference;
    # a convex skirt envelope is not a substitute for that relationship.
    def shirt_contact_sample(y,dx,dz):
        direction=(dx,dz)
        best=None
        for k in range(0,len(ref_indices),3):
            ids=ref_indices[k:k+3]
            tri=[ref_positions[i] for i in ids]
            if max(abs(v[0]-hips[0]) for v in tri)>.26:continue
            if not min(v[1] for v in tri)<=y<=max(v[1] for v in tri):continue
            hits=[]
            for u,v in ((0,1),(1,2),(2,0)):
                p,q=tri[u],tri[v]
                if (p[1]<=y<q[1]) or (q[1]<=y<p[1]):
                    f=(y-p[1])/(q[1]-p[1])
                    bary=[0.,0.,0.]
                    bary[u],bary[v]=1.-f,f
                    hits.append(((p[0]+f*(q[0]-p[0])-hips[0],
                                  p[2]+f*(q[2]-p[2])-hips[2]),bary))
            if len(hits)!=2:continue
            (p,pw),(q,qw)=hits
            edge=(q[0]-p[0],q[1]-p[1])
            den=cross2(direction,edge)
            if abs(den)<1e-9:continue
            radius=cross2(p,edge)/den
            f=cross2(p,direction)/den
            if not (0<=f<=1 and .035<radius<.27):continue
            if best is not None and radius<=best[0]:continue
            weights={}
            for idx,p0,q0 in zip(ids,pw,qw):
                bary=(1.-f)*p0+f*q0
                for joint,weight in zip(ref_joints[idx],ref_weights[idx]):
                    weights[joint]=weights.get(joint,0.)+bary*weight
            best=(radius,weights)
        return best

    hip_joint=target_joint[target_human["hips"]]
    leg_centers={}
    for side in ("left","right"):
        leg_centers[side]=[target_rest[target_joint[target_human[side+k]]][12:15]
                           for k in ("UpperLeg","LowerLeg","Foot")]
    def trouser_ease(v):
        x,y,z=v
        side=min(leg_centers,key=lambda k:abs(x-leg_centers[k][0][0]))
        a,b,c=leg_centers[side]
        hi,lo=(a,b) if y>=b[1] else (b,c)
        t=max(0.,min(1.,(hi[1]-y)/max(.001,hi[1]-lo[1])))
        cx=hi[0]+(lo[0]-hi[0])*t
        cz=hi[2]+(lo[2]-hi[2])*t
        waist=smooth(hips[1]-.19,hips[1]-.065,y)
        cx=cx*(1.-waist)+hips[0]*waist
        cz=cz*(1.-waist)+hips[2]*waist
        ease=1.045+.015*waist
        return (cx+(x-cx)*ease,y,cz+(z-cz)*ease)

    # Different geometry: transfer the original weighted hoodie/trouser
    # vertices onto Shino's skin using the matching humanoid bind matrices.
    d,srcbuf=source(cache,"HairSample_Male.vrm")
    _,donor=body(d)
    donor_skin=d["skins"][donor["skin"]]
    donor_human={x["node"]:x["bone"] for x in d["extensions"]["VRM"]["humanoid"]["humanBones"]}
    parents={child:i for i,node in enumerate(d["nodes"]) for child in node.get("children",[])}
    mapping={}
    for i,node in enumerate(donor_skin["joints"]):
        j=node
        while j not in donor_human and j in parents:j=parents[j]
        key=donor_human.get(j)
        if key in target_human and target_human[key] in target_joint:
            mapping[i]=target_joint[target_human[key]]
    donor_bind=read(d,srcbuf,donor_skin["inverseBindMatrices"])
    # Fit the inner trousers first, so the outer hoodie can be fitted to both bottoms.
    pants_tri=[]
    for category,name in [("Bottoms","WardrobeBottomTrousers"),("Tops","WardrobeTopHoodie")]:
        p=garment(d,donor,category)
        attrs=p["attributes"]
        indexes=[v[0] for v in read(d,srcbuf,p["indices"])]
        selected=sorted(set(indexes))
        remap={v:i for i,v in enumerate(selected)}
        pos=read(d,srcbuf,attrs["POSITION"])
        normals=read(d,srcbuf,attrs["NORMAL"])
        uv=read(d,srcbuf,attrs["TEXCOORD_0"])
        joints=read(d,srcbuf,attrs["JOINTS_0"])
        weights=read(d,srcbuf,attrs["WEIGHTS_0"])
        out_pos=[];out_joints=[];out_weights=[]
        for v in selected:
            combined={}
            result=[0.,0.,0.]
            total=0.
            for j,w in zip(joints[v],weights[v]):
                if w<1e-6:continue
                if j not in mapping:raise RuntimeError("Unmapped garment joint: "+name+" "+str(j))
                k=mapping[j]
                local=point(donor_bind[j],pos[v])
                # Narrow the male cut moderately while retaining fabric ease.
                if category=="Tops":
                    local=(local[0]*0.97,local[1],local[2]*0.97)
                fitted=point(target_rest[k],local)
                for a in range(3):result[a]+=fitted[a]*w
                total+=w
                combined[k]=combined.get(k,0.)+w
            if total<1e-6:raise RuntimeError("Unweighted garment vertex")
            pairs=sorted(combined.items(),key=lambda x:-x[1])[:4]
            norm=sum(w for _,w in pairs)
            fitted=tuple(x/total for x in result)
            out_pos.append(trouser_ease(fitted) if category=="Bottoms" else fitted)
            out_joints.append(tuple([j for j,w in pairs]+[0]*(4-len(pairs))))
            out_weights.append(tuple([w/norm for j,w in pairs]+[0.]*(4-len(pairs))))
        if len(selected)<100:raise RuntimeError("Garment geometry unexpectedly small")
        def pin_waist(i,amount):
            # Match the stable pelvis at the shared seam. Blend back into
            # original weights above/below it; do not modify the skeleton.
            if amount<=0:return
            weights={}
            for j,w in zip(out_joints[i],out_weights[i]):
                if w>1e-6:weights[j]=weights.get(j,0.)+w*(1-amount)
            weights[hip_joint]=weights.get(hip_joint,0.)+amount
            pairs=sorted(weights.items(),key=lambda x:-x[1])[:4]
            total=sum(w for j,w in pairs)
            out_joints[i]=tuple([j for j,w in pairs]+[0]*(4-len(pairs)))
            out_weights[i]=tuple([w/total for j,w in pairs]+[0.]*(4-len(pairs)))
        if category=="Bottoms":
            old_waist=max(v[1] for v in out_pos)
            for i,(x,y,z) in enumerate(out_pos):
                band=smooth(old_waist-.20,old_waist,y)
                y+=(pants_waist-old_waist)*band
                dx,dz=x-hips[0],z-hips[2]
                radius=math.hypot(dx,dz)
                if radius>1e-6 and y>=shirt_hem-.015:
                    # Fit the high edge INSIDE the uniform top, never
                    # expand the top of the trousers through the shirt.
                    outer=section_radius(top_tri,max(y,shirt_hem+.005),dx/radius,dz/radius)
                    if outer>0:
                        target=min(radius,max(.025,outer-.009))
                        amount=smooth(shirt_hem-.015,shirt_hem+.012,y)
                        radius2=radius+(target-radius)*amount
                        x,z=hips[0]+dx/radius*radius2,hips[2]+dz/radius*radius2
                    pin_waist(i,smooth(shirt_hem-.05,pants_waist,y)*.85)
                out_pos[i]=(x,y,z)
            pants_tri=[tuple(out_pos[remap[k]] for k in indexes[i:i+3]) for i in range(0,len(indexes),3)]
            pants_positions=list(out_pos)
        else:
            # Preserve the full donor hoodie for trousers. The prior
            # per-vertex hem fit shortened only some neighboring vertices,
            # and its cubic easing could reverse the vertical derivative.
            # A separate skirt cut is generated below from this same mesh.
            hoodie_positions=list(out_pos)
            hoodie_joints=list(out_joints)
            hoodie_weights=list(out_weights)
        # Preserve the donor normal orientation; rebuild deformed normals
        # from the mesh without merging unrelated coincident vertices.
        def fitted_normals(positions):
            sums=[[0.,0.,0.] for _ in positions]
            for k in range(0,len(indexes),3):
                ids=[remap[v] for v in indexes[k:k+3]]
                a,b,c=[positions[v] for v in ids]
                ab=[b[j]-a[j] for j in range(3)]
                ac=[c[j]-a[j] for j in range(3)]
                normal=(ab[1]*ac[2]-ab[2]*ac[1],ab[2]*ac[0]-ab[0]*ac[2],ab[0]*ac[1]-ab[1]*ac[0])
                for v in ids:
                    original=normals[selected[v]]
                    sign=1. if sum(x*z for x,z in zip(original,normal))>=0 else -1.
                    for j in range(3):sums[v][j]+=sign*normal[j]
            result=[]
            for i,normal in enumerate(sums):
                length=math.sqrt(sum(v*v for v in normal))
                result.append(tuple(v/length for v in normal) if length>1e-9 else normals[selected[i]])
            return result
        out_normals=fitted_normals(out_pos) if category=="Bottoms" else [normals[v] for v in selected]
        q={"attributes":{
            "POSITION":accessor(out_pos,"VEC3",5126,34962),
            "NORMAL":accessor(out_normals,"VEC3",5126,34962),
            "TEXCOORD_0":accessor([uv[v] for v in selected],"VEC2",5126,34962),
            "JOINTS_0":accessor(out_joints,"VEC4",5123,34962),
            "WEIGHTS_0":accessor(out_weights,"VEC4",5126,34962)},
            "indices":accessor([(remap[i],) for i in indexes],"SCALAR",5125,34963),
            "material":material(d,srcbuf,p["material"],name),"mode":4}
        add_mesh(name,q)
        if category=="Tops":
            # The donor hoodie is closed by a 28-triangle fan at its hem.
            # This cap is invisible from the exterior, but a skirt cannot
            # pass through it. Remove only the exact fan in skirt outfits.
            # No exterior positions, normals, UVs or skin weights change.
            center_candidates={tuple(round(v,5) for v in hoodie_positions[i])
                for i in range(len(hoodie_positions))
                if math.hypot(hoodie_positions[i][0]-hips[0],hoodie_positions[i][2]-hips[2])<.045
                and .84<hoodie_positions[i][1]<.90}
            if len(center_candidates)!=1:
                raise RuntimeError("Expected one welded hoodie hem center")
            center=next(iter(center_candidates))
            cap=[];remaining=[];rim_vertices={}
            rim_edges=set()
            def key(i):return tuple(round(v,5) for v in hoodie_positions[i])
            for k in range(0,len(indexes),3):
                ids=[remap[v] for v in indexes[k:k+3]]
                if any(key(i)==center for i in ids):
                    others=[i for i in ids if key(i)!=center]
                    if len(others)!=2 or any(not .76<hoodie_positions[i][1]<.82 for i in others):
                        raise RuntimeError("Hood cap topology unexpected")
                    cap.append(ids)
                    rim_edges.add(tuple(sorted(key(i) for i in others)))
                    for i in others:rim_vertices[key(i)]=i
                else:remaining.extend(ids)
            if len(cap)!=28 or len(rim_edges)!=28 or len(rim_vertices)!=28:
                raise RuntimeError("Exact hoodie cap fan not found")
            from collections import Counter
            degree=Counter(v for edge in rim_edges for v in edge)
            if set(degree.values())!={2}:
                raise RuntimeError("Hood hem is not a closed ring")
            open_hoodie=copy.deepcopy(q)
            open_hoodie["indices"]=accessor([(i,) for i in remaining],"SCALAR",5125,34963)
            hoodmat=copy.deepcopy(doc["materials"][q["material"]])
            hoodmat["name"]="WardrobeOpenHoodie"
            open_hoodie["material"]=len(doc["materials"])
            doc["materials"].append(hoodmat)
            add_mesh("WardrobeOpenHoodie",open_hoodie)
            # Fit the hoodie to the original skirt, never the skirt to
            # the hoodie. Match the uniform's hem height and measure the
            # real skirt cross section, with a small outer-layer allowance.
            # Keep the original skirt faces, UVs, normals and weights.
            global_hem=min(hoodie_positions[i][1] for i in rim_vertices.values())
            # Match the original shirt hem instead of shortening the
            # fitted hoodie above it to avoid the collision test.
            fitted_hem=shirt_hem-.005
            pivot=max(skirt_waist+.095,fitted_hem+.20)
            arm_set={target_joint[target_human[side+k]] for side in ("left","right")
                     for k in ("UpperArm","LowerArm","Hand","Shoulder")}
            skin_tri=[tri for prim in doc["meshes"][base["mesh"]]["primitives"]
                      if "_Body_" in doc["materials"][prim["material"]].get("name","")
                      and "_SKIN" in doc["materials"][prim["material"]].get("name","")
                      for tri in indexed_triangles(prim)]
            # A ray through a pleat valley is not a safe outer garment
            # envelope: an adjacent peak can penetrate the chord between
            # hoodie vertices. Measure the convex support of the real
            # upper skirt over a narrow vertical band instead.
            dirs=[(math.cos(i*math.tau/48),math.sin(i*math.tau/48)) for i in range(48)]
            def skirt_envelope(y,ux,uz):
                if y>skirt_waist+.030:return 0.
                # Use local horizontal skirt slices, not the convex hull
                # of an entire 92 mm band of pleated fabric. A broader
                # hull produces a protruding artificial waistband.
                level=min(y,skirt_waist-.002)
                points=[]
                for height in (level-.012,level,level+.012):
                    for tri in skirt_tri:
                        for p,q in zip(tri,tri[1:]+tri[:1]):
                            if (p[1]<=height<q[1]) or (q[1]<=height<p[1]):
                                t=(height-p[1])/(q[1]-p[1])
                                points.append((p[0]+t*(q[0]-p[0])-hips[0],
                                               p[2]+t*(q[2]-p[2])-hips[2]))
                if not points:return section_radius(skirt_tri,level,ux,uz)
                supports=[max(x*a+z*b for x,z in points)+.012 for a,b in dirs]
                return min(h/(ux*a+uz*b) for h,(a,b) in zip(supports,dirs) if ux*a+uz*b>.10)
            arm_axes={}
            for side in ("left","right"):
                arm_axes[side]=[target_rest[target_joint[target_human[side+k]]][12:15]
                                for k in ("UpperArm","LowerArm","Hand")]
            skin_points={v for tri in skin_tri for v in tri}
            def arm_projection(v,a,b):
                axis=tuple(b[k]-a[k] for k in range(3))
                offset=tuple(v[k]-a[k] for k in range(3))
                t=sum(x*y for x,y in zip(axis,offset))/max(1e-9,sum(x*x for x in axis))
                center=tuple(a[k]+axis[k]*max(0.,min(1.,t)) for k in range(3))
                return center,math.dist(v,center),t
            # The loose male donor sleeve is wider than needed on this
            # avatar. Reduce only excess fabric around the actual rest
            # arm, preserving longitudinal length and skin clearance.
            sleeve_sections={}
            for side,(a,b,c) in arm_axes.items():
                sections=[]
                for start,end in ((a,b),(b,c)):
                    samples=[]
                    for v in skin_points:
                        _,r,t=arm_projection(v,start,end)
                        if -.10<=t<=1.10 and r<.070:samples.append((t,r))
                    sections.append(samples)
                sleeve_sections[side]=sections
            narrowed=0
            silhouette_reductions=[]
            authored_contact_count=0
            authored_rim_count=0
            fitted_pos=[];fitted_j=[];fitted_w=[]
            for i,(x,y,z) in enumerate(hoodie_positions):
                dx,dz=x-hips[0],z-hips[2]
                radius=math.hypot(dx,dz)
                # Geometry selection uses position rather than split UV
                # vertex identity so all coincident hem vertices remain
                # coincident. The sleeves and upper body are untouched.
                arm=sum(w for j,w in zip(hoodie_joints[i],hoodie_weights[i]) if j in arm_set)
                amount=(1.-smooth(global_hem+.045,pivot,y))*(1.-smooth(.23,.31,abs(dx)))
                if arm>.45 or radius<1e-6:amount=0.
                # Keep the vertical map monotone: using a smoothstep
                # blend for a large upward displacement can fold the
                # lower torso over itself. The affine stretch below
                # the pivot preserves ring order.
                lift=fitted_hem-global_hem
                height_blend=max(0.,min(1.,(pivot-y)/max(.001,pivot-global_hem)))
                ny=y+lift*height_blend*(1.-smooth(.23,.31,abs(dx))) if arm<=.45 and radius>=1e-6 else y
                reference_contact=None
                if amount>0:
                    ux,uz=dx/radius,dz/radius
                    outer=skirt_envelope(ny,ux,uz)
                    skin=section_radius(skin_tri,ny,ux,uz)
                    uniform=section_radius(top_tri,max(ny,shirt_hem+.002),ux,uz)
                    # Outside the skirt and body, but no wider than the
                    # original uniform unless coverage actually needs it.
                    # Build 92's posed-triangle diagnostics locate the
                    # remaining contact exclusively in the negative-Z
                    # lower hem quadrants during alternating strides.
                    # Provide local radial ease there, not a raised hem
                    # or a broad convex outline over the entire skirt.
                    hem_falloff=1.-smooth(fitted_hem+.018,fitted_hem+.065,ny)
                    stride_ease=.024*smooth(.35,.75,-uz)*hem_falloff
                    # The preceding allowance reduced 54 intersections to
                    # five, in three triangles at x=.065-.111, z=-.169
                    # to -.151 and y=.912-.914. Add a smoothly tapered
                    # allowance in these diagonal quadrants (both sides
                    # for alternating strides), rather than raising the
                    # hem or increasing the entire waistband radius.
                    diagonal_ease=.012*smooth(.16,.30,abs(ux))*(1.-smooth(.68,.85,abs(ux)))
                    stride_ease+=diagonal_ease*smooth(.55,.78,-uz)*hem_falloff
                    # Keep the measured animated-contact quadrants from
                    # Build 93, but stop inflating every other direction
                    # into an artificial bell-shaped waist. The skirt
                    # support already includes a 12 mm safety margin.
                    contact_zone=smooth(.20,.55,-uz)*hem_falloff
                    old_clearance=outer+.010+stride_ease
                    old_target=max(old_clearance,skin+.014,uniform+.008,.045)
                    old_nr=radius+(old_target-radius)*amount
                    if ny<skirt_waist+.018:
                        old_nr=max(old_nr,old_clearance)
                    # Outside the actual skirt slice, a small fabric
                    # allowance is enough. Preserve the full conservative
                    # clearance only at the verified negative-Z hem.
                    # Start from the actual ray/triangle section, not the
                    # convex support plus worst-case stride allowances.
                    # Animated contact is handled by the hem drivers below.
                    skirt_radius=section_radius(skirt_tri,min(ny,skirt_waist-.002),ux,uz) if ny<skirt_waist+.018 else 0.
                    # Allow the short hem chords to span nearby pleat
                    # peaks at rest, but do not bake stride expansion.
                    # outer already includes a 12 mm support margin;
                    # retain only 4 mm of it around the rest section.
                    # The old convex support can still produce a broad
                    # shelf even after removing stride expansion. Limit
                    # its contribution to nearby ray sections, rather
                    # than treating all pleat peaks as a solid outline.
                    neighbor_radius=skirt_radius
                    if skirt_radius>0.:
                        for angle in (-.10,.10):
                            ca,sa=math.cos(angle),math.sin(angle)
                            neighbor_radius=max(neighbor_radius,section_radius(
                                skirt_tri,min(ny,skirt_waist-.002),ux*ca-uz*sa,ux*sa+uz*ca))
                    local_clearance=neighbor_radius+.003 if neighbor_radius>0. else 0.
                    skirt_clearance=max(local_clearance,min(max(0.,outer-.012),local_clearance+.003))
                    target=max(skirt_clearance,skin+.009,uniform+.005,.045)
                    nr=radius+(target-radius)*amount
                    if ny<skirt_waist+.018:
                        nr=max(nr,skirt_clearance)
                    nr=min(nr,old_nr)
                    # The visible resting waist is the authored shirt
                    # surface plus a very small fabric allowance. The
                    # remaining torso blends into the donor hoodie.
                    if ny<=skirt_waist+.035:
                        for extra in (0.,.006,.012,.024,.036):
                            reference_contact=shirt_contact_sample(max(ny,shirt_hem+.002)+extra,ux,uz)
                            if reference_contact is not None:break
                        if reference_contact is not None:
                            authored_contact_count+=1
                            if key(i) in rim_vertices:authored_rim_count+=1
                            rest_radius,reference_weights=reference_contact
                            strength=(1.-smooth(skirt_waist+.005,skirt_waist+.035,ny))*amount
                            desired=max(rest_radius+.0025,skin+.004)
                            nr=nr+(desired-nr)*strength
                    if ny<fitted_hem+.075:
                        silhouette_reductions.append(old_nr-nr)
                    x,z=hips[0]+ux*nr,hips[2]+uz*nr
                # Above the skirt transition the donor is still a loose
                # male torso. Shape it to the actual avatar's shirt and
                # skin rather than retaining that oversized outline.
                # Leave shoulder, sleeves, collar and the lower contact
                # band alone; fade smoothly into the existing hem fit.
                torso_fit=smooth(skirt_waist+.035,skirt_waist+.12,ny)*(1.-smooth(1.26,1.38,ny))
                torso_fit*=1.-smooth(.22,.30,abs(dx))
                torso_fit*=1.-smooth(.20,.45,arm)
                if torso_fit>0 and radius>1e-6:
                    ux,uz=dx/radius,dz/radius
                    current=math.hypot(x-hips[0],z-hips[2])
                    reference=section_radius(top_tri,ny,ux,uz)
                    body_radius=section_radius(skin_tri,ny,ux,uz)
                    if reference>.035:
                        target=max(reference+.009,body_radius+.012)
                        fitted_radius=current+(min(current,target)-current)*torso_fit
                        x,z=hips[0]+ux*fitted_radius,hips[2]+uz*fitted_radius
                if arm>.55 and abs(dx)>.26:
                    side=min(arm_axes,key=lambda k:abs(x-arm_axes[k][1][0]))
                    a,b,c=arm_axes[side]
                    v=(x,ny,z)
                    candidates=[arm_projection(v,a,b),arm_projection(v,b,c)]
                    seg=min(range(2),key=lambda k:candidates[k][1])
                    center,r,t=candidates[seg]
                    if r>.001 and -.05<t<1.10:
                        envelope=max((rad for u,rad in sleeve_sections[side][seg] if abs(t-u)<.19),default=.023)
                        new_r=min(r,max(r*.78,envelope+.009))
                        if new_r<r-1e-5:
                            x,ny,z=(center[k]+(v[k]-center[k])*new_r/r for k in range(3))
                            narrowed+=1
                fitted_pos.append((x,ny,z))
                # The lower hem follows pelvis like the original high
                # waistband, avoiding independent leg-driven stretching.
                weights={}
                pin=amount*.98
                for j,w in zip(hoodie_joints[i],hoodie_weights[i]):
                    if w>1e-7:weights[j]=weights.get(j,0.)+w*(1.-pin)
                weights[hip_joint]=weights.get(hip_joint,0.)+pin
                if reference_contact is not None:
                    strength=(1.-smooth(skirt_waist+.005,skirt_waist+.035,ny))*amount
                    # Use the shirt's actual rigging instead of assuming
                    # the entire lower garment is rigidly pelvis pinned.
                    weights={j:w*(1.-strength) for j,w in weights.items()}
                    for j,w in reference_contact[1].items():
                        if w>1e-7:weights[j]=weights.get(j,0.)+w*strength
                pairs=sorted(weights.items(),key=lambda v:-v[1])[:4]
                total=sum(w for j,w in pairs)
                fitted_j.append(tuple([j for j,w in pairs]+[0]*(4-len(pairs))))
                fitted_w.append(tuple([w/total for j,w in pairs]+[0.]*(4-len(pairs))))
            actual_hem=min(fitted_pos[i][1] for i in rim_vertices.values())
            if abs(actual_hem-fitted_hem)>.002 or actual_hem>shirt_hem:
                raise RuntimeError("Fitted hoodie hem does not cover reference shirt hem")
            print("WARDROBE_REFERENCE_HEM",actual_hem,"original",shirt_hem)
            if authored_contact_count<28 or authored_rim_count<28:
                raise RuntimeError("Missing original shirt surface/skin correspondence at hem")
            print("WARDROBE_AUTHORED_CONTACT",authored_contact_count,"rim",authored_rim_count)
            if not silhouette_reductions or max(silhouette_reductions)<.005:
                raise RuntimeError("Hoodie silhouette correction did not reduce excess hem width")
            print("WARDROBE_HEM_RADIAL_REDUCTION",max(silhouette_reductions),
                  "mean",sum(silhouette_reductions)/len(silhouette_reductions))
            if narrowed<30:raise RuntimeError("Fitted sleeve geometry not found")
            print("WARDROBE_FITTED_SLEEVES",narrowed,"vertices, original arm lengths preserved")
            open_hoodie["attributes"]["POSITION"]=accessor(fitted_pos,"VEC3",5126,34962)
            open_hoodie["attributes"]["NORMAL"]=accessor(fitted_normals(fitted_pos),"VEC3",5126,34962)
            open_hoodie["attributes"]["JOINTS_0"]=accessor(fitted_j,"VEC4",5123,34962)
            open_hoodie["attributes"]["WEIGHTS_0"]=accessor(fitted_w,"VEC4",5126,34962)
            # The VRM omits hidden torso skin. Use the authored uniform's
            # lower torso as an opaque inner shirt, not a new skirt or
            # a dynamically stretched mesh. Its original weights follow
            # the same waist as the original skirt in every animation.
            lining=copy.deepcopy(garment(doc,base,"Tops"))
            lining.pop("targets",None)
            la=lining["attributes"]
            lp=read(doc,buf,la["POSITION"])
            lj=read(doc,buf,la["JOINTS_0"])
            lw=read(doc,buf,la["WEIGHTS_0"])
            li=[v[0] for v in read(doc,buf,lining["indices"])]
            lining_ids=[]
            for k in range(0,len(li),3):
                tri=li[k:k+3]
                if max(lp[i][1] for i in tri)>max(skirt_waist+.075,fitted_hem+.12):continue
                if max(abs(lp[i][0]-hips[0]) for i in tri)>.23:continue
                if any(sum(w for j,w in zip(lj[i],lw[i]) if j in arm_set)>.25 for i in tri):continue
                lining_ids.extend(tri)
            if len(lining_ids)<30:raise RuntimeError("Original torso lining not found")
            lining["indices"]=accessor([(i,) for i in lining_ids],"SCALAR",5125,34963)
            lm=copy.deepcopy(doc["materials"][lining["material"]])
            lm["name"]="WardrobeWaistLining"
            lm["doubleSided"]=True
            lining["material"]=len(doc["materials"])
            doc["materials"].append(lm)
            # Add an opaque recessed hem return using the actual fitted
            # perimeter and matching skin weights. The original skirt
            # and all exterior garment geometry remain unchanged.
            edge_vertices={}
            for i in remaining:
                if key(i) in rim_vertices:edge_vertices[key(i)]=i
            if len(edge_vertices)!=28:raise RuntimeError("Hem perimeter missing")
            ring=sorted(edge_vertices,key=lambda k:math.atan2(
                fitted_pos[edge_vertices[k]][2]-hips[2],
                fitted_pos[edge_vertices[k]][0]-hips[0]))
            if {tuple(sorted((ring[i],ring[(i+1)%28]))) for i in range(28)}!=rim_edges:
                raise RuntimeError("Hem perimeter connectivity mismatch")
            ids=[edge_vertices[k] for k in ring]
            outer=[fitted_pos[i] for i in ids]
            # Independent pelvis-child translation drivers, one for each
            # actual welded hem vertex. Bind transforms leave the base
            # geometry unchanged. Adjacent sectors share weights, so
            # contact bends the fabric locally instead of inflating it.
            driver_joints=[]
            hip_node=target_human["hips"]
            hip_rest=target_rest[hip_joint]
            for sector,position in enumerate(outer):
                node_id=len(doc["nodes"])
                doc["nodes"].append({"name":"HOOD_HEM_%02d"%sector,
                                     "translation":list(point(target_bind[hip_joint],position))})
                doc["nodes"][hip_node].setdefault("children",[]).append(node_id)
                driver_joints.append(len(target_nodes))
                target_joint[node_id]=len(target_nodes)
                target_nodes.append(node_id)
                rest=list(hip_rest)
                rest[12:15]=position
                target_rest.append(rest)
                target_bind.append(inverse(rest))
            target_skin["inverseBindMatrices"]=accessor(target_bind,"MAT4",5126,None)
            angles=[math.atan2(z-hips[2],x-hips[0]) for x,y,z in outer]
            sectors={k:i for i,k in enumerate(ring)}
            for i,(x,y,z) in enumerate(fitted_pos):
                if y>fitted_hem+.110 or math.hypot(x-hips[0],z-hips[2])<.01:continue
                original_arm=sum(w for j,w in zip(hoodie_joints[i],hoodie_weights[i]) if j in arm_set)
                if original_arm>.45:continue
                fade=1.-smooth(fitted_hem+.018,fitted_hem+.110,y)
                fade*=1.-smooth(.23,.31,abs(x-hips[0]))
                weights_by_joint={j:w for j,w in zip(fitted_j[i],fitted_w[i]) if w>1e-7}
                transfer=weights_by_joint.get(hip_joint,0.)*fade
                if transfer<1e-7:continue
                if key(i) in sectors:
                    left=right=sectors[key(i)]
                    mix=0.
                else:
                    angle=math.atan2(z-hips[2],x-hips[0])
                    if angle<angles[0]:angle+=math.tau
                    left=next((j for j in range(27) if angles[j]<=angle<angles[j+1]),27)
                    right=(left+1)%28
                    end=angles[right] if right else angles[0]+math.tau
                    mix=(angle-angles[left])/max(1e-6,end-angles[left])
                weights_by_joint[hip_joint]-=transfer
                for sector,part in ((left,1.-mix),(right,mix)):
                    j=driver_joints[sector]
                    weights_by_joint[j]=weights_by_joint.get(j,0.)+transfer*part
                pairs=sorted(((j,w) for j,w in weights_by_joint.items() if w>1e-7),key=lambda v:-v[1])[:4]
                total=sum(w for j,w in pairs)
                fitted_j[i]=tuple([j for j,w in pairs]+[0]*(4-len(pairs)))
                fitted_w[i]=tuple([w/total for j,w in pairs]+[0.]*(4-len(pairs)))
            open_hoodie["attributes"]["JOINTS_0"]=accessor(fitted_j,"VEC4",5123,34962)
            open_hoodie["attributes"]["WEIGHTS_0"]=accessor(fitted_w,"VEC4",5126,34962)
            print("WARDROBE_LOCAL_HEM_DRIVERS",len(driver_joints))
            cx,cy,cz=(sum(v[k] for v in outer)/28 for k in range(3))
            inner=[(cx+(x-cx)*.68,y+.022,cz+(z-cz)*.68) for x,y,z in outer]
            positions=outer+inner+[(cx,cy+.040,cz)]
            joints=[fitted_j[i] for i in ids]+[(hip_joint,0,0,0)]*29
            weights=[fitted_w[i] for i in ids]+[(1.,0.,0.,0.)]*29
            texcoords=[uv[selected[i]] for i in ids]
            cu=tuple(sum(v[k] for v in texcoords)/28 for k in range(2))
            texcoords += [tuple(.68*v[k]+.32*cu[k] for k in range(2)) for v in texcoords]+[cu]
            triangles=[]
            for i in range(28):
                n=(i+1)%28
                triangles.extend((i,n,n+28,i,n+28,i+28,i+28,n+28,56))
            edges=Counter(tuple(sorted((triangles[i+j],triangles[i+(j+1)%3])))
                          for i in range(0,len(triangles),3) for j in range(3))
            if {e for e,n in edges.items() if n==1}!={tuple(sorted((i,(i+1)%28))) for i in range(28)} or any(n not in (1,2) for n in edges.values()):
                raise RuntimeError("Hem return topology is not a continuous disk")
            fm=copy.deepcopy(hoodmat)
            fm["name"]="WardrobeWaistFacing"
            fm["alphaMode"]="OPAQUE"
            fm.pop("alphaCutoff",None)
            fm.pop("normalTexture",None)
            fm["doubleSided"]=True
            facing={"attributes":{
                "POSITION":accessor(positions,"VEC3",5126,34962),
                "NORMAL":accessor([(0.,-1.,0.)]*57,"VEC3",5126,34962),
                "TEXCOORD_0":accessor(texcoords,"VEC2",5126,34962),
                "JOINTS_0":accessor(joints,"VEC4",5123,34962),
                "WEIGHTS_0":accessor(weights,"VEC4",5126,34962)},
                "indices":accessor([(i,) for i in triangles],"SCALAR",5125,34963),
                "material":len(doc["materials"]),"mode":4}
            doc["materials"].append(fm)
            add_mesh("WardrobeWaistLining",lining)
            add_mesh("WardrobeWaistFacing",facing)
            print("WARDROBE_WAIST_FACING",len(triangles)//3,"triangles")
            print("WARDROBE_WAIST_LINING",len(lining_ids)//3,"authored torso triangles")
            skirt_source=garment(doc,base,"Bottoms")
            for label,mi in [("Original",skirt_source["material"]),
                             ("Uniform",next(i for i,v in enumerate(doc["materials"]) if v.get("name")=="WardrobeBottomUniform"))]:
                variant=copy.deepcopy(skirt_source)
                variant.pop("targets",None)
                mat=copy.deepcopy(doc["materials"][mi])
                name_layer="WardrobeLayeredSkirt"+label
                mat["name"]=name_layer
                variant["material"]=len(doc["materials"])
                doc["materials"].append(mat)
                add_mesh(name_layer,variant)
                assert variant["attributes"]==skirt_source["attributes"] and variant["indices"]==skirt_source["indices"]
            print("WARDROBE_ORIGINAL_SKIRT_FIDELITY exact","hoodie_hem",global_hem,"fitted_hem",fitted_hem,"uniform_hem",shirt_hem)
        print("WARDROBE_GEOMETRY",name,len(selected),"vertices",len(indexes)//3,"triangles",
              "bounds",q["attributes"]["POSITION"],doc["accessors"][q["attributes"]["POSITION"]]["min"],doc["accessors"][q["attributes"]["POSITION"]]["max"])
    # Physically separate original skirt and body skin from the multi-
    # surface body, so visibility is node-level, not fragment discard.
    original=doc["meshes"][base["mesh"]]["primitives"]
    skin_prims=[v for v in original if "_Body_" in doc["materials"][v["material"]].get("name","") and "_SKIN" in doc["materials"][v["material"]].get("name","")]
    skirt_prim=garment(doc,base,"Bottoms")
    def split_original(name,prims):
        copied=copy.deepcopy(prims)
        for prim in copied:prim.pop("targets",None)
        add_mesh(name,copied)
    split_original("OriginalSkirt",[skirt_prim])
    split_original("OriginalSkin",skin_prims)
    doc["meshes"][base["mesh"]]["primitives"]=[v for v in original if v not in skin_prims and v is not skirt_prim]
    # Three coverage masks: trousers, hoodie with skirt, and both. Hide
    # only covered triangles; keep head/neck, hands and exposed lower leg.
    # The physical body underneath is never reshaped or rescaled.
    waist=max(v[1] for v in pants_positions)-.010
    cuff=min(v[1] for v in pants_positions)+.025
    neck_y=target_rest[target_joint[target_human["neck"]]][13]
    hand_x=min(abs(target_rest[target_joint[target_human[side+"Hand"]]][12]-hips[0]) for side in ("left","right"))
    arm_joints={target_joint[target_human[side+k]] for side in ("left","right") for k in ("UpperArm","LowerArm","Shoulder")}
    for mask,pants,hood in [("Trousers",True,False),("Hoodie",False,True),("Both",True,True)]:
        kept_primitives=[]
        removed=retained=0
        hood_bottom=min(v[1] for v in hoodie_positions if abs(v[0]-hips[0])<.24)+.035
        for prim in skin_prims:
            mat=doc["materials"][prim["material"]]
            attrs=prim["attributes"]
            pos=read(doc,buf,attrs["POSITION"])
            joints=read(doc,buf,attrs["JOINTS_0"])
            weights=read(doc,buf,attrs["WEIGHTS_0"])
            ids=[v[0] for v in read(doc,buf,prim["indices"])]
            kept=[]
            for i in range(0,len(ids),3):
                tri=ids[i:i+3]
                center=[sum(pos[k][j] for k in tri)/3. for j in range(3)]
                x,y,z=center
                covered=pants and cuff<y<waist and abs(x-hips[0])<.30
                if hood:
                    arm=sum(w for k in tri for j,w in zip(joints[k],weights[k]) if j in arm_joints)/3.
                    torso=hood_bottom<y<neck_y-.035 and abs(x-hips[0])<.24
                    if not pants:
                        # The layered outfit has an open fabric hem. The
                        # original continuous pelvis/lower torso must
                        # remain beneath it, including all triangles
                        # connecting the thighs to the hips. Never use
                        # the hoodie opening itself as a body cut plane.
                        preserve_y=max(skirt_waist+.015,hips[1]+.12)
                        torso=torso and all(pos[k][1]>preserve_y for k in tri) and arm<.20
                    sleeve=arm>.60 and abs(x-hips[0])<hand_x-.025 and y>hood_bottom
                    if not pants:
                        # A sleeve may hide upper-arm skin, but never
                        # remove wrist/hand triangles or lower torso.
                        sleeve=sleeve and all(pos[k][1]>preserve_y for k in tri)
                    covered=covered or torso or sleeve
                if mask=="Hoodie" and min(pos[k][1] for k in tri)<preserve_y and abs(x-hips[0])<.24 and covered:
                    raise RuntimeError("Layered body mask cut into lower torso")
                if covered:removed+=1
                else:
                    kept.extend(tri)
                    retained+=1
            if not kept:continue
            q=copy.deepcopy(prim)
            q.pop("targets",None)
            q["indices"]=accessor([(i,) for i in kept],"SCALAR",5125,34963)
            skinmat=copy.deepcopy(mat)
            skinmat["name"]="WardrobeBody"+mask+"Skin"+str(len(kept_primitives))
            q["material"]=len(doc["materials"])
            doc["materials"].append(skinmat)
            kept_primitives.append(q)
        if removed<100 or retained<100 or not kept_primitives:
            raise RuntimeError("Invalid coverage mask "+mask)
        add_mesh("WardrobeBody"+mask,kept_primitives)
        print("WARDROBE_BODY_MASK",mask,"removed",removed,"retained",retained,"waist",waist,"hood_bottom",hood_bottom)
    buf.extend(b"\0"*((-len(buf))%4))
    doc["buffers"][0]["byteLength"]=len(buf)
    return struct.pack("<II",len(buf),0x004E4942)+buf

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
    top_tri=indexed_triangles(garment(doc,base,"Tops"))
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
        if category=="Bottoms":
            # An opaque fitted inner garment covers the lower torso even
            # if the source VRM has intentional cutouts under its uniform.
            # Reuse the trousers' fitted pelvis/crotch and skin weights,
            # but clip the legs at the upper thigh, above the skirt hem.
            liner_pos=[];liner_norm=[];liner_uv=[];liner_j=[];liner_w=[];liner_ids=[]
            cutoff=.765
            def liner_vertex(i):
                return (out_pos[i],out_normals[i],uv[selected[i]],out_joints[i],out_weights[i])
            def liner_cut(a,b):
                t=(cutoff-a[0][1])/(b[0][1]-a[0][1])
                v=[tuple(x+(y-x)*t for x,y in zip(a[k],b[k])) for k in range(3)]
                combined={}
                for endpoint,amount in ((a,1.-t),(b,t)):
                    for j,w in zip(endpoint[3],endpoint[4]):
                        combined[j]=combined.get(j,0.)+w*amount
                pairs=sorted(combined.items(),key=lambda x:-x[1])[:4]
                total=sum(w for j,w in pairs)
                return (*v,tuple([j for j,w in pairs]+[0]*(4-len(pairs))),
                        tuple([w/total for j,w in pairs]+[0.]*(4-len(pairs))))
            for k in range(0,len(indexes),3):
                poly=[liner_vertex(remap[i]) for i in indexes[k:k+3]]
                clipped=[]
                for a,b in zip(poly[-1:]+poly[:-1],poly):
                    ai=a[0][1]>=cutoff;bi=b[0][1]>=cutoff
                    if ai!=bi:clipped.append(liner_cut(a,b))
                    if bi:clipped.append(b)
                if len(clipped)<3:continue
                start=len(liner_pos)
                for v,n,tex,js,ws in clipped:
                    liner_pos.append(v);liner_norm.append(n);liner_uv.append(tex);liner_j.append(js);liner_w.append(ws)
                for j in range(1,len(clipped)-1):liner_ids.extend((start,start+j,start+j+1))
            if len(liner_ids)<100:raise RuntimeError("Missing fitted inner coverage")
            mat={"name":"WardrobeLayeredLiner","doubleSided":True,
                 "pbrMetallicRoughness":{"baseColorFactor":[.065,.065,.080,1.],"metallicFactor":0.,"roughnessFactor":1.}}
            mi=len(doc["materials"]);doc["materials"].append(mat)
            add_mesh("WardrobeLayeredLiner",{"attributes":{
                "POSITION":accessor(liner_pos,"VEC3",5126,34962),
                "NORMAL":accessor(liner_norm,"VEC3",5126,34962),
                "TEXCOORD_0":accessor(liner_uv,"VEC2",5126,34962),
                "JOINTS_0":accessor(liner_j,"VEC4",5123,34962),
                "WEIGHTS_0":accessor(liner_w,"VEC4",5126,34962)},
                "indices":accessor([(i,) for i in liner_ids],"SCALAR",5125,34963),
                "material":mi,"mode":4})
            print("WARDROBE_LAYERED_LINER",len(liner_ids)//3,"faces")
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
            def blend_weights(parts):
                combined={}
                for js,ws,amount in parts:
                    for j,w in zip(js,ws):
                        if w>1e-7:combined[j]=combined.get(j,0.)+w*amount
                pairs=sorted(combined.items(),key=lambda x:-x[1])[:4]
                total=sum(w for _,w in pairs)
                if total<1e-8:raise RuntimeError("Unweighted skirt seam")
                return tuple([j for j,w in pairs]+[0]*(4-len(pairs))),tuple([w/total for j,w in pairs]+[0.]*(4-len(pairs)))
            # Intersect each angular ray with the actual 28-edge rim.
            # Interpolate exactly the same endpoint skin weights.
            seam_joints=hoodie_joints
            seam_weights=hoodie_weights
            def seam(angle):
                direction=(math.cos(angle),math.sin(angle))
                for edge in rim_edges:
                    i,j=[rim_vertices[v] for v in edge]
                    a,b=hoodie_positions[i],hoodie_positions[j]
                    v=(a[0]-hips[0],a[2]-hips[2])
                    e=(b[0]-a[0],b[2]-a[2])
                    den=cross2(direction,e)
                    if abs(den)<1e-9:continue
                    rad=cross2(v,e)/den
                    t=cross2(v,direction)/den
                    if rad>0 and -1e-7<=t<=1.0000001:
                        t=max(0.,min(1.,t))
                        js,ws=blend_weights([(seam_joints[i],seam_weights[i],1.-t),(seam_joints[j],seam_weights[j],t)])
                        return (1.-t)*a[1]+t*b[1],rad,js,ws
                raise RuntimeError("Ray missed exact hoodie rim")
            global_hem=min(hoodie_positions[i][1] for i in rim_vertices.values())
            print("WARDROBE_OPEN_HOOD",len(cap),"cap faces removed",len(remaining)//3,"exterior faces unchanged")
            skirt_source=garment(doc,base,"Bottoms")
            sa=skirt_source["attributes"]
            sp=read(doc,buf,sa["POSITION"])
            sn=read(doc,buf,sa["NORMAL"])
            sj=read(doc,buf,sa["JOINTS_0"])
            sw=read(doc,buf,sa["WEIGHTS_0"])
            su=read(doc,buf,sa["TEXCOORD_0"])
            si=[v[0] for v in read(doc,buf,skirt_source["indices"])]
            source_tris=[si[k:k+3] for k in range(0,len(si),3)]
            chosen=sorted(set(si))
            old_bottom=min(sp[i][1] for i in chosen)
            target_bottom=min(old_bottom-.055,global_hem-.100)
            # Translation-only cloth drivers, independent of the original
            # spring skirt chains. Their bind poses are in the original skin.
            # Fit two rows of angular drivers around the real skin envelope.
            # No extra skeleton or per-frame triangle collision is needed.
            sectors=24
            rows=(global_hem+.008,global_hem-.036,target_bottom)
            body_points=[]
            for prim in doc["meshes"][base["mesh"]]["primitives"]:
                name=doc["materials"][prim["material"]].get("name","")
                if "_Body_" not in name or "_SKIN" not in name:continue
                pa=read(doc,buf,prim["attributes"]["POSITION"])
                for i in set(v[0] for v in read(doc,buf,prim["indices"])):
                    x,y,z=pa[i]
                    if target_bottom-.055<y<global_hem+.055 and abs(x-hips[0])<.30:
                        body_points.append((x,y,z))
            if len(body_points)<20:raise RuntimeError("Missing thigh surface for skirt fitting")
            directions=[(math.cos(i*2*math.pi/sectors),math.sin(i*2*math.pi/sectors)) for i in range(sectors)]
            def row_radii(y):
                points=[(x-hips[0],z-hips[2]) for x,h,z in body_points if abs(h-y)<.045]
                if not points:raise RuntimeError("No skin in skirt driver row")
                supports=[max(x*dx+z*dz for x,z in points)+.014 for dx,dz in directions]
                return [min(s/(dx*nx+dz*nz) for s,(nx,nz) in zip(supports,directions) if dx*nx+dz*nz>.10)
                        for dx,dz in directions]
            ring_radii=[[seam(i*2*math.pi/sectors)[1] for i in range(sectors)],
                        row_radii(rows[1]),row_radii(rows[2])]
            ring_joints=[]
            hip_node=target_human["hips"]
            hip_matrix=target_rest[hip_joint]
            for row,y in enumerate(rows):
                ids=[]
                for sector,(dx,dz) in enumerate(directions):
                    r=ring_radii[row][sector]
                    pos=(hips[0]+dx*r,y,hips[2]+dz*r)
                    node_id=len(doc["nodes"])
                    doc["nodes"].append({"name":f"CLOTH_RING_{row}_{sector}","translation":point(target_bind[hip_joint],pos)})
                    doc["nodes"][hip_node].setdefault("children",[]).append(node_id)
                    ids.append(len(target_nodes))
                    target_nodes.append(node_id)
                    matrix=list(hip_matrix)
                    matrix[12:15]=pos
                    target_bind.append(tuple(inverse(matrix)))
                ring_joints.append(ids)
            target_skin["inverseBindMatrices"]=accessor(target_bind,"MAT4",5126,None)
            print("WARDROBE_CLOTH_DRIVERS",len(ring_joints)*sectors,"radii",min(map(min,ring_radii)),max(map(max,ring_radii)))
            # Both garments share the same two angular drivers at the rim.
            # Only the open hoodie's bottom 65 mm receives new weights;
            # exterior bind positions, normals, UVs and faces stay exact.
            def angular_driver(dx,dz,row):
                angle=(math.atan2(dz,dx)%(2*math.pi))*sectors/(2*math.pi)
                s0=int(angle)%sectors
                s1=(s0+1)%sectors
                f=angle-int(angle)
                return (ring_joints[row][s0],ring_joints[row][s1]),(1.-f,f),s0,s1,f
            new_hood_j=[];new_hood_w=[]
            for v,js,ws in zip(hoodie_positions,hoodie_joints,hoodie_weights):
                dx,dz=v[0]-hips[0],v[2]-hips[2]
                radial=math.hypot(dx,dz)
                amount=0.
                if radial>.035 and abs(dx)<.28 and v[1]<global_hem+.09:
                    sy,sr,_,_=seam(math.atan2(dz,dx))
                    if abs(radial-sr)<.095:
                        amount=1.-smooth(.003,.065,v[1]-sy)
                if amount>0:
                    dj,dw,_,_,_=angular_driver(dx,dz,0)
                    js,ws=blend_weights([(js,ws,1.-amount),(dj,dw,amount)])
                new_hood_j.append(js);new_hood_w.append(ws)
            open_hoodie["attributes"]["JOINTS_0"]=accessor(new_hood_j,"VEC4",5123,34962)
            open_hoodie["attributes"]["WEIGHTS_0"]=accessor(new_hood_w,"VEC4",5126,34962)
            # Resolve each skirt seam ray against the *actual* two hood
            # rim endpoints after reweighting, not against independent
            # uniformly spaced angular drivers. With translation-only
            # drivers the same weights exactly follow the skinned edge.
            seam_joints=new_hood_j
            seam_weights=new_hood_w
            # Construct an explicitly open annular fabric surface. The
            # source skirt contains internal/cap faces which cannot be
            # safely remapped into a narrow band: they span the interior.
            # Sample the original outer fabric UVs by horizontal ray,
            # preserving the original textures on a regular pleated shell.
            def sample_source(angle,y):
                direction=(math.cos(angle),math.sin(angle))
                y=max(old_bottom+.0008,min(skirt_waist-.0008,y))
                best=None
                for tri in source_tris:
                    if not min(sp[i][1] for i in tri)<=y<=max(sp[i][1] for i in tri):
                        continue
                    hits=[]
                    for a,b in zip(tri,tri[1:]+tri[:1]):
                        pa,pb=sp[a],sp[b]
                        if (pa[1]<=y<pb[1]) or (pb[1]<=y<pa[1]):
                            t=(y-pa[1])/(pb[1]-pa[1])
                            hits.append(((pa[0]+t*(pb[0]-pa[0])-hips[0],
                                          pa[2]+t*(pb[2]-pa[2])-hips[2]),
                                         tuple(su[a][j]+t*(su[b][j]-su[a][j]) for j in range(2))))
                    if len(hits)!=2:continue
                    (a,au),(b,bu)=hits
                    edge=(b[0]-a[0],b[1]-a[1])
                    den=cross2(direction,edge)
                    if abs(den)<1e-9:continue
                    rad=cross2(a,edge)/den
                    t=cross2(a,direction)/den
                    if rad>0 and -1e-7<=t<=1.0000001 and (best is None or rad>best[0]):
                        best=(rad,tuple(au[j]+t*(bu[j]-au[j]) for j in range(2)))
                if best is not None:return best
                # At the uneven source hem some rays miss all triangles.
                # Use the closest source surface sample in angle and height.
                def distance(i):
                    dx,dz=sp[i][0]-hips[0],sp[i][2]-hips[2]
                    r=math.hypot(dx,dz)
                    return (sp[i][1]-y)**2+.028*(1.-(dx*direction[0]+dz*direction[1])/max(r,.0001))+.001*(r<.035)
                i=min(chosen,key=distance)
                return math.hypot(sp[i][0]-hips[0],sp[i][2]-hips[2]),su[i]
            # Include every actual hoodie rim angle, so the hidden return
            # follows its irregular polygon rather than an approximation.
            angles=[i*2*math.pi/96 for i in range(96)]
            angles.extend(math.atan2(v[2]-hips[2],v[0]-hips[0])%(2*math.pi)
                          for v in rim_vertices)
            angles=sorted(set(angles))
            angles=[v for i,v in enumerate(angles) if i==0 or v-angles[i-1]>.0005]
            if 2*math.pi-angles[-1]<.0005:angles.pop()
            angular_count=len(angles)
            # Top return, exact rim, two transition rows and lower pleats.
            # All mesh rows are strictly ordered in height, with no cap,
            # inner cross-section, long chords or upward bone rotations.
            row_count=9
            new_pos=[];new_j=[];new_w=[];new_uv=[]
            for row in range(row_count):
                for angle in angles:
                    dx,dz=math.cos(angle),math.sin(angle)
                    seam_y,seam_radius,rim_j,rim_w=seam(angle)
                    # The top edge is physically joined to the exact
                    # hoodie perimeter. It is not a second overlapping
                    # garment surface above the opening.
                    levels=(seam_y,seam_y-.006,seam_y-.012,
                            (seam_y-.012+rows[1])*.5,rows[1],
                            rows[1]+(target_bottom-rows[1])*.25,
                            rows[1]+(target_bottom-rows[1])*.50,
                            rows[1]+(target_bottom-rows[1])*.75,target_bottom)
                    y=levels[row]
                    a=0 if row<=4 else 1
                    b=a+1
                    aj,aw,s0,s1,f=angular_driver(dx,dz,a)
                    bj,bw,_,_,_=angular_driver(dx,dz,b)
                    if a==0:aj,aw=rim_j,rim_w
                    mix=(smooth(.015,seam_y-rows[1],seam_y-y) if a==0 else
                         max(0.,min(1.,(rows[a]-y)/(rows[a]-rows[b]))))
                    inner=seam_radius-.008*smooth(0.,.014,seam_y-y)
                    r0=inner if a==0 else ring_radii[a][s0]*(1.-f)+ring_radii[a][s1]*f
                    r1=ring_radii[b][s0]*(1.-f)+ring_radii[b][s1]*f
                    # Shallow outward-only pleat relief: never cut into
                    # the measured leg envelope at a pleat valley.
                    pleat=.007*(.5+.5*math.cos(20*angle))*smooth(.014,.062,seam_y-y)
                    radius=r0*(1.-mix)+r1*mix+pleat
                    if radius<=.025:raise RuntimeError("Invalid layered skirt radius")
                    new_pos.append((hips[0]+dx*radius,y,hips[2]+dz*radius))
                    js,ws=blend_weights([(aj,aw,1.-mix),(bj,bw,mix)])
                    new_j.append(js);new_w.append(ws)
                    source_t=max(0.,min(1.,(seam_y-y)/(seam_y-target_bottom)))
                    _,uv=sample_source(angle,skirt_waist+(old_bottom-skirt_waist)*source_t)
                    new_uv.append(uv)
            # Adjacent rings share vertices; the wrap uses the exact
            # same geometric vertex, with no cross-interior triangles.
            indices=[]
            for row in range(row_count-1):
                for k in range(angular_count):
                    j=(k+1)%angular_count
                    a=row*angular_count+k;b=row*angular_count+j
                    c=(row+1)*angular_count+k;d=(row+1)*angular_count+j
                    indices.extend((a,b,c,b,d,c))
            sums=[[0.,0.,0.] for _ in new_pos]
            for k in range(0,len(indices),3):
                ids=indices[k:k+3]
                v,u,t=[new_pos[i] for i in ids]
                ab=[u[j]-v[j] for j in range(3)]
                ac=[t[j]-v[j] for j in range(3)]
                normal=(ab[1]*ac[2]-ab[2]*ac[1],ab[2]*ac[0]-ab[0]*ac[2],ab[0]*ac[1]-ab[1]*ac[0])
                for i in ids:
                    for j in range(3):sums[i][j]+=normal[j]
            new_normals=[]
            for i,normal in enumerate(sums):
                length=math.sqrt(sum(v*v for v in normal))
                if length<1e-10:raise RuntimeError("Degenerate layered fabric normal")
                new_normals.append(tuple(v/length for v in normal))
            layered={"attributes":{
                "POSITION":accessor(new_pos,"VEC3",5126,34962),
                "NORMAL":accessor(new_normals,"VEC3",5126,34962),
                "TEXCOORD_0":accessor(new_uv,"VEC2",5126,34962),
                "JOINTS_0":accessor(new_j,"VEC4",5123,34962),
                "WEIGHTS_0":accessor(new_w,"VEC4",5126,34962)},
                "indices":accessor([(i,) for i in indices],"SCALAR",5125,34963),
                "mode":4}
            print("WARDROBE_OPEN_SKIRT_SHELL",angular_count,row_count,len(indices)//3)
            for label,mi in [("Original",skirt_source["material"]),
                             ("Uniform",next(i for i,v in enumerate(doc["materials"]) if v.get("name")=="WardrobeBottomUniform"))]:
                variant=copy.deepcopy(layered)
                mat=copy.deepcopy(doc["materials"][mi])
                name_layer="WardrobeLayeredSkirt"+label
                mat["name"]=name_layer
                mat["doubleSided"]=True
                variant["material"]=len(doc["materials"])
                doc["materials"].append(mat)
                add_mesh(name_layer,variant)
            print("WARDROBE_INNER_SKIRT","actual_hem",global_hem,"original_skirt_hem",old_bottom,"layered_hem",target_bottom)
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
                        preserve_y=max(hips[1]+.12,global_hem+.22)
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

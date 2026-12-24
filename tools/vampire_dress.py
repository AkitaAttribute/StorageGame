"""Deterministic fitted gothic dress for the existing Sendagaya Shino VRM skin.

All meshes share the avatar's original glTF skin and inverse bind matrices.
No Blender dependency, downloaded art, duplicate skeleton, or runtime mesh build.
"""
import math

COLORS = {
    "BodiceBlack": (.085,.055,.115,1),
    "VelvetShadow": (.16,.045,.13,1),
    "VelvetWine": (.38,.035,.103,1),
    "VelvetHighlight": (.56,.085,.17,1),
    "AntiqueGold": (.69,.47,.26,1),
    "GoldHighlight": (.89,.69,.41,1),
    "IvoryLace": (.93,.85,.82,1),
    "BlackLace": (.045,.032,.062,1),
    "GarnetGem": (.78,.045,.17,1),
    "CapePlum": (.24,.045,.13,1),
}

def add_vampire_dress(doc, read, accessor, add_mesh, target_joint,
                      target_human, target_rest, hips, skirt_waist, skirt_primitive):
    human = target_human
    joint = target_joint
    pelvis = joint[human["hips"]]
    spine = joint[human["spine"]]
    chest = joint[human.get("chest",human["spine"])]
    upper = [joint[human[s+"UpperArm"]] for s in ("left","right")]
    forearms = [joint[human[s+"LowerArm"]] for s in ("left","right")]
    x0,_,z0 = hips
    pts = read(skirt_primitive["attributes"]["POSITION"])
    ids = [int(v[0]) for v in read(skirt_primitive["indices"])]
    hem = max(.30,min(min(pts[i][1] for i in ids)+.015,skirt_waist-.34))
    if not (.20 < hem < skirt_waist-.25):
        raise RuntimeError("Vampire dress expected a knee-level original skirt hem")
    mid=(hem+skirt_waist)*.5
    bust=max(min(target_rest[chest][13]-.085,skirt_waist+.38),skirt_waist+.225)
    materials={}
    for name,color in COLORS.items():
        materials[name]=len(doc["materials"])
        doc["materials"].append({
            "name":"WardrobeVampire"+name,"doubleSided":True,
            "pbrMetallicRoughness":{
                "baseColorFactor":list(color),
                "metallicFactor":.64 if "Gold" in name else 0.,
                "roughnessFactor":.32 if "Gold" in name or "Gem" in name else .86,
            }})
    surfaces={"top":{},"bottom":{}}
    def emit(slot,material,positions,faces,bones,uv=None):
        assert len(positions)==len(bones) and faces
        normals=[[0.,0.,0.] for _ in positions]
        for a,b,c in faces:
            pa,pb,pc=(positions[k] for k in (a,b,c))
            u=[pb[i]-pa[i] for i in range(3)]
            v=[pc[i]-pa[i] for i in range(3)]
            n=(u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0])
            for k in (a,b,c):
                for i in range(3): normals[k][i]+=n[i]
        normals=[tuple(c/(math.sqrt(sum(a*a for a in n)) or 1.) for c in n) for n in normals]
        js=[];ws=[]
        for weights in bones:
            total=sum(weights.values())
            ordered=sorted(weights.items(),key=lambda item:-item[1])[:4]
            js.append(tuple([k for k,w in ordered]+[0]*(4-len(ordered))))
            ws.append(tuple([w/total for k,w in ordered]+[0.]*(4-len(ordered))))
        item={"attributes":{
            "POSITION":accessor(positions,"VEC3",5126,34962),
            "NORMAL":accessor(normals,"VEC3",5126,34962),
            "TEXCOORD_0":accessor(uv if uv is not None else [(0.,0.)]*len(positions),"VEC2",5126,34962),
            "JOINTS_0":accessor(js,"VEC4",5123,34962),
            "WEIGHTS_0":accessor(ws,"VEC4",5126,34962),
            },"indices":accessor([(i,) for t in faces for i in t],"SCALAR",5125,34963),
            "material":materials[material],"mode":4}
        surfaces[slot].setdefault(material,[]).append(item)
    def waist(y):
        a=max(0.,min(1.,(y-skirt_waist)/.21))*.62
        return {pelvis:1.-a,spine:a}
    def ring(slot,material,levels,sides=64,phase=0.):
        # level = (height, x radius, z radius, scallop radius, petals, weights)
        verts=[];bones=[];uv=[];faces=[]
        for j,(y,rx,rz,teeth,petals,w) in enumerate(levels):
            for i in range(sides+1):
                t=2*math.pi*(i%sides)/sides+phase
                spike=teeth*max(0.,math.cos((t-phase)*petals))**8
                scale=1.+spike
                verts.append((x0+rx*scale*math.cos(t),
                              y+teeth*.19*math.cos((t-phase)*petals),
                              z0+rz*scale*math.sin(t)))
                bones.append(w);uv.append((i/sides,j/max(1,len(levels)-1)))
        for j in range(len(levels)-1):
            for i in range(sides):
                a=j*(sides+1)+i;b=a+sides+1
                faces.extend(((a,b,a+1),(a+1,b,b+1)))
        emit(slot,material,verts,faces,bones,uv)
    def ribbon(slot,material,points,width,weights):
        verts=[];bones=[];faces=[]
        for x,y,z in points:
            verts.extend(((x-width/2,y,z),(x+width/2,y,z)))
            bones.extend((weights,weights))
        for i in range(len(points)-1):
            a=2*i;faces.extend(((a,a+2,a+1),(a+1,a+2,a+3)))
        emit(slot,material,verts,faces,bones)
    def brooch(slot,material,x,y,z,rx,ry,bone):
        vertices=[(x,y,z-.018)]
        for i in range(16):
            angle=i*math.pi/8
            vertices.append((x+rx*math.cos(angle),y+ry*math.sin(angle),z))
        emit(slot,material,vertices,[(0,i+1,(i+1)%16+1) for i in range(16)],[{bone:1.}]*17)
    # Corseted upper body; panel seams and gold trim are individual materials.
    ring("top","BodiceBlack",[
        (skirt_waist-.02,.154,.125,0.,1,waist(skirt_waist)),
        (skirt_waist+.15,.140,.11,0.,1,waist(skirt_waist+.15)),
        (bust,.168,.125,0.,1,{chest:.86,spine:.14}),
        (bust+.085,.148,.106,0.,1,{chest:1.})],48)
    ring("top","VelvetWine",[
        (skirt_waist+.015,.16,.13,0.,1,waist(skirt_waist)),
        (bust-.065,.169,.13,0.,1,{chest:.8,spine:.2})],48,math.pi/6)
    for y in (skirt_waist+.022,skirt_waist+.12,bust-.025):
        ring("top","AntiqueGold",[(y,.158,.13,0.,1,waist(y)),
                                     (y+.010,.162,.135,0.,1,waist(y+.01))],48)
    front=z0-.146
    for side in (-1,1):
        x=x0+side*.049
        ribbon("top","AntiqueGold",[(x,skirt_waist+.03,front),
                                    (x,bust-.048,front-.014)],.009,{spine:.7,pelvis:.3})
        for i in range(6):
            y=skirt_waist+.05+i*(bust-skirt_waist-.13)/5
            ribbon("top","GoldHighlight",[(x-.010,y,front-.009),
                                           (x+.010,y+.007,front-.009)],.005,{spine:.7,pelvis:.3})
    for i in range(6):
        y=skirt_waist+.06+i*(bust-skirt_waist-.14)/5
        a=x0+(-.05 if i%2 else .05)
        b=x0+(.05 if i%2 else -.05)
        ribbon("top","BlackLace",[(a,y,front-.019),(b,y+.027,front-.019)],.007,{spine:.7,pelvis:.3})
    ring("top","BlackLace",[(bust+.06,.149,.112,0.,1,{chest:1.}),
                            (bust+.10,.125,.098,0.,1,{chest:1.})],48)
    brooch("top","AntiqueGold",x0,bust+.065,front-.017,.047,.051,chest)
    brooch("top","GarnetGem",x0,bust+.065,front-.026,.031,.037,chest)
    # Fitted pointed shoulder pauldrons, lace cuffs, and cape fins.
    for i,side in enumerate((-1,1)):
        arm=upper[i]
        bx=x0+side*.16
        ay=target_rest[arm][13]-.04
        az=target_rest[arm][14]
        paul=[(bx,ay+.065,az-.017),
              (bx+side*.11,ay+.042,az),
              (bx+side*.139,ay-.052,az+.014),
              (bx+side*.065,ay-.113,az+.004)]
        emit("top","BodiceBlack",paul,[(0,1,2),(0,2,3)],[{arm:1.}]*4)
        ribbon("top","AntiqueGold",paul[:3],.012,{arm:1.})
        brooch("top","GarnetGem",bx+side*.068,ay+.012,az-.028,.018,.026,arm)
        fore=forearms[i]
        cy=target_rest[fore][13]-.075
        cx=target_rest[fore][12]
        cz=target_rest[fore][14]
        cuff=[];weights=[];faces=[]
        for layer in (0,1):
            for k in range(25):
                angle=(k%24)*math.pi/12
                tooth=(.11 if layer else 0.)*max(0.,math.cos(12*angle))**8
                radius=(.055 if not layer else .073)*(1.+tooth)
                cuff.append((cx+radius*math.cos(angle),cy-layer*.031,cz+radius*math.sin(angle)))
                weights.append({fore:1.})
        for k in range(24):
            a=k;b=k+25;faces.extend(((a,b,a+1),(a+1,b,b+1)))
        emit("top","IvoryLace",cuff,faces,weights)
        fin=[(x0+side*.13,bust-.02,z0+.085),
             (x0+side*.27,bust-.23,z0+.115),
             (x0+side*.37,skirt_waist-.20,z0+.13),
             (x0+side*.31,skirt_waist-.34,z0+.12)]
        emit("top","CapePlum",fin,[(0,1,2),(0,2,3)],[{chest:.4,pelvis:.6}]*4)
        ribbon("top","AntiqueGold",fin[:3],.012,{chest:.4,pelvis:.6})
    # Layered, knee-length skirt with eight pointed bat-wing expansions.
    base=skirt_waist-.024
    ring("bottom","BodiceBlack",[
        (base,.146,.126,0.,1,{pelvis:1.}),
        (base-.075,.210,.176,0.,1,{pelvis:1.}),
        (mid,.380,.320,.26,8,{pelvis:1.}),
        (hem+.047,.405,.343,.19,8,{pelvis:1.}),
        (hem,.386,.325,.21,8,{pelvis:1.})])
    ring("bottom","AntiqueGold",[
        (hem+.082,.395,.331,.20,8,{pelvis:1.}),
        (hem+.067,.400,.341,.20,8,{pelvis:1.})])
    ring("bottom","VelvetShadow",[
        (base-.015,.149,.119,0.,1,{pelvis:1.}),
        (mid+.05,.309,.255,.10,8,{pelvis:1.}),
        (hem+.012,.334,.28,.13,8,{pelvis:1.})])
    ring("bottom","VelvetWine",[
        (base-.01,.145,.117,0.,1,{pelvis:1.}),
        (mid+.035,.29,.235,.03,8,{pelvis:1.}),
        (hem+.008,.312,.26,.09,8,{pelvis:1.})])
    ring("bottom","AntiqueGold",[
        (base+.03,.157,.133,0.,1,{pelvis:1.}),
        (base+.011,.161,.137,0.,1,{pelvis:1.})])
    for i in range(4):
        y=hem+.022+i*.065
        z=z0-(.312-i*.032)
        ribbon("bottom","VelvetHighlight",[(x0-.083,y,z),(x0+.083,y,z)],
               .017,{pelvis:1.})
    for side in (-1,1):
        ribbon("bottom","AntiqueGold",[
            (x0+side*.10,base-.022,z0-.14),
            (x0+side*.19,mid,z0-.264),
            (x0+side*.28,hem+.063,z0-.32)],.013,{pelvis:1.})
    for slot in ("top","bottom"):
        add_mesh("WardrobeVampire"+("Top" if slot=="top" else "Bottom"),
                 [primitive for items in surfaces[slot].values() for primitive in items])
    print("VAMPIRE_DRESS_GENERATED",sum(map(len,surfaces["top"].values())),
          sum(map(len,surfaces["bottom"].values())),"hem",hem)

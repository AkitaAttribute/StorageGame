"""Deterministic fitted gothic dress for the existing Sendagaya Shino VRM skin.

All meshes share the avatar's original glTF skin and inverse bind matrices.
No Blender dependency, downloaded art, duplicate skeleton, or runtime mesh build.
"""
import math

COLORS = {
    "BodiceBlack": (.013,.009,.019,1),
    "VelvetShadow": (.030,.009,.021,1),
    "VelvetWine": (.105,.004,.017,1),
    "VelvetHighlight": (.20,.015,.043,1),
    "AntiqueGold": (.31,.17,.049,1),
    "GoldHighlight": (.47,.29,.09,1),
    "IvoryLace": (.70,.61,.57,1),
    "BlackLace": (.006,.004,.012,1),
    "GarnetGem": (.35,.008,.03,1),
    "CapePlum": (.072,.007,.022,1),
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
    hem = max(.28,min(min(pts[i][1] for i in ids)-.13,skirt_waist-.45))
    if not (.20 < hem < skirt_waist-.25):
        raise RuntimeError("Vampire dress expected a knee-level original skirt hem")
    mid=(hem+skirt_waist)*.5
    bust=max(min(target_rest[chest][13]-.125,skirt_waist+.34),skirt_waist+.225)
    chest_x=target_rest[chest][12]
    chest_z=target_rest[chest][14]
    def chest_shift(y):
        alpha=max(0.,min(1.,(y-skirt_waist)/max(.01,bust-skirt_waist)))
        return ((chest_x-x0)*alpha,(chest_z-z0)*alpha)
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
                dx,dz=chest_shift(y) if slot=="top" else (0.,0.)
                verts.append((x0+dx+rx*scale*math.cos(t),
                              y+teeth*.19*math.cos((t-phase)*petals),
                              z0+dz+rz*scale*math.sin(t)))
                bones.append(w);uv.append((i/sides,j/max(1,len(levels)-1)))
        for j in range(len(levels)-1):
            for i in range(sides):
                a=j*(sides+1)+i;b=a+sides+1
                if levels[0][0]<levels[-1][0]:
                    faces.extend(((a,a+1,b),(a+1,b+1,b)))
                else:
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
        (bust+.036,.143,.104,0.,1,{chest:1.})],48)
    ring("top","VelvetWine",[
        (skirt_waist+.015,.16,.13,0.,1,waist(skirt_waist)),
        (bust-.065,.169,.13,0.,1,{chest:.8,spine:.2})],48,math.pi/6)
    for y in (skirt_waist+.022,skirt_waist+.12,bust-.025):
        ring("top","AntiqueGold",[(y,.158,.13,0.,1,waist(y)),
                                     (y+.010,.162,.135,0.,1,waist(y+.01))],48)
    front=(chest_z+z0)*.5-.13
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
    ring("top","BlackLace",[(bust+.017,.148,.109,0.,1,{chest:1.}),
                            (bust+.054,.121,.092,0.,1,{chest:1.})],48)
    # A fitted breastbone gem, rather than a floating disk in front of the chest.
    brooch("top","AntiqueGold",chest_x,bust+.018,chest_z-.13,.039,.045,chest)
    brooch("top","GarnetGem",chest_x,bust+.018,chest_z-.14,.026,.032,chest)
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
        hand=joint[human["leftHand" if side==-1 else "rightHand"]]
        # Skinned, tapered full sleeves along the existing upper/lower arm chain.
        control=[target_rest[j][12:15] for j in (arm,fore,hand)]
        sleeve_vertices=[];sleeve_bones=[];sleeve_faces=[]
        for row,(p,radius) in enumerate(zip(control,(.076,.064,.052))):
            prev=control[max(0,row-1)]
            nxt=control[min(2,row+1)]
            tangent=[nxt[k]-prev[k] for k in range(3)]
            length=math.sqrt(sum(v*v for v in tangent)) or 1.
            tangent=[v/length for v in tangent]
            along=[0.,0.,1.]
            projection=sum(a*b for a,b in zip(along,tangent))
            axis=[along[k]-projection*tangent[k] for k in range(3)]
            axis_len=math.sqrt(sum(v*v for v in axis)) or 1.
            axis=[v/axis_len for v in axis]
            other=[tangent[1]*axis[2]-tangent[2]*axis[1],
                   tangent[2]*axis[0]-tangent[0]*axis[2],
                   tangent[0]*axis[1]-tangent[1]*axis[0]]
            bones={arm:1.} if row==0 else ({arm:.18,fore:.82} if row==1 else {fore:1.})
            for seg in range(25):
                theta=(seg%24)*math.pi/12
                sleeve_vertices.append(tuple(p[k]+radius*(axis[k]*math.cos(theta)+other[k]*math.sin(theta)) for k in range(3)))
                sleeve_bones.append(bones)
        for row in range(2):
            for seg in range(24):
                a=row*25+seg;b=a+25
                sleeve_faces.extend(((a,b,a+1),(a+1,b,b+1)))
        emit("top","BodiceBlack",sleeve_vertices,sleeve_faces,sleeve_bones)
        # Thin crimson piping follows each forearm; the ivory cuff stays at the wrist.
        ribbon("top","VelvetWine",[tuple(control[1]),tuple(control[2])],.013,{fore:1.})
        cy=target_rest[hand][13]+.025
        cx=target_rest[hand][12]
        cz=target_rest[hand][14]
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
        (base-.075,.195,.161,0.,1,{pelvis:1.}),
        (mid,.310,.260,.06,8,{pelvis:1.}),
        (hem+.048,.333,.275,.065,8,{pelvis:1.}),
        (hem,.317,.267,.08,8,{pelvis:1.})])
    ring("bottom","AntiqueGold",[
        (hem+.081,.334,.277,.067,8,{pelvis:1.}),
        (hem+.068,.338,.279,.071,8,{pelvis:1.})])
    ring("bottom","VelvetShadow",[
        (base-.015,.149,.119,0.,1,{pelvis:1.}),
        (mid+.05,.277,.226,.04,8,{pelvis:1.}),
        (hem+.012,.304,.249,.055,8,{pelvis:1.})])
    ring("bottom","VelvetWine",[
        (base-.01,.145,.117,0.,1,{pelvis:1.}),
        (mid+.035,.266,.218,.025,8,{pelvis:1.}),
        (hem+.008,.291,.24,.047,8,{pelvis:1.})])
    ring("bottom","AntiqueGold",[
        (base+.03,.157,.133,0.,1,{pelvis:1.}),
        (base+.011,.161,.137,0.,1,{pelvis:1.})])
    for i in range(4):
        y=hem+.022+i*.070
        z=z0-(.292-i*.028)
        ribbon("bottom","VelvetHighlight",[(x0-.083,y,z),(x0+.083,y,z)],
               .017,{pelvis:1.})
    for side in (-1,1):
        ribbon("bottom","AntiqueGold",[
            (x0+side*.10,base-.022,z0-.14),
            (x0+side*.16,mid,z0-.24),
            (x0+side*.23,hem+.063,z0-.274)],.013,{pelvis:1.})
    # Sharp eight-point hanging outer skirt panels: triangular, not a balloon hem.
    for point_index in range(8):
        theta=2*math.pi*point_index/8
        def edge(angle,r,y):
            return (x0+r*math.cos(angle),y,z0+r*math.sin(angle))
        panel=[
            edge(theta,.22,base-.075),
            edge(theta-.32,.29,mid+.035),
            edge(theta,.365,hem-.045),
            edge(theta+.32,.29,mid+.035)]
        emit("bottom","BodiceBlack",panel,[(0,1,2),(0,2,3)],[{pelvis:1.}]*4)
        # No longitudinal ribbon: it read as a detached metal spear in render.
        ribbon("bottom","AntiqueGold",[panel[1],panel[2],panel[3]],.008,{pelvis:1.})
    for slot in ("top","bottom"):
        add_mesh("WardrobeVampire"+("Top" if slot=="top" else "Bottom"),
                 [primitive for items in surfaces[slot].values() for primitive in items])
    print("VAMPIRE_DRESS_GENERATED",sum(map(len,surfaces["top"].values())),
          sum(map(len,surfaces["bottom"].values())),"hem",hem)

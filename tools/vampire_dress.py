"""Deterministic fitted gothic dress for the existing Sendagaya Shino VRM skin.

All meshes share the avatar's original glTF skin and inverse bind matrices.
No Blender dependency, downloaded art, duplicate skeleton, or runtime mesh build.
"""
import math

COLORS = {
    "BodiceBlack": (.013,.009,.019,1),
    "VelvetShadow": (.030,.009,.021,1),
    "VelvetWine": (.065,.003,.013,1),
    "VelvetHighlight": (.135,.009,.031,1),
    "AntiqueGold": (.47,.29,.13,1),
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
        (skirt_waist+.15,.112,.093,0.,1,waist(skirt_waist+.15)),
        (bust,.168,.125,0.,1,{chest:.86,spine:.14}),
        (bust+.036,.143,.104,0.,1,{chest:1.})],48)
    ring("top","VelvetWine",[
        (skirt_waist+.015,.145,.118,0.,1,waist(skirt_waist)),
        (bust-.065,.151,.119,0.,1,{chest:.8,spine:.2})],48,math.pi/6)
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
    brooch("top","AntiqueGold",chest_x,bust+.018,chest_z-.108,.029,.034,chest)
    brooch("top","GarnetGem",chest_x,bust+.018,chest_z-.118,.020,.024,chest)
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
        for row,(p,radius) in enumerate(zip(control,(.076,.061,.083))):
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
    # Reference: exposed wine-red ruffles beneath a curved, open-front
    # embroidered overskirt. All trim shares the same deformation field.
    base=skirt_waist-.024
    length=base-hem
    legs=[joint[human[side+"UpperLeg"]] if side+"UpperLeg" in human else pelvis for side in ("left","right")]
    def cloth(t,y):
        fade=max(0.,min(1.,(base-y)/length))**1.5*.38
        left=.5+.5*math.cos(t)
        weights={pelvis:1.-fade}
        weights[legs[0]]=weights.get(legs[0],0.)+fade*left
        weights[legs[1]]=weights.get(legs[1],0.)+fade*(1.-left)
        return weights
    def profile(t,u,offset=0.):
        flare=max(0.,min(1.,u))**.72
        rx=.145+.232*flare
        rz=.125+.190*flare
        fold=(.009+.022*u)*math.cos(12*t)+.010*u*math.cos(6*t)
        return (x0+(rx+fold+offset)*math.cos(t),base-length*u,
                z0+(rz+fold+offset)*math.sin(t))
    def patch(mat,rows,cols,fn):
        p=[];w=[];faces=[]
        for j in range(rows+1):
            for i in range(cols+1):
                t,y,pos=fn(i/cols,j/rows)
                p.append(pos);w.append(cloth(t,y))
        for j in range(rows):
            for i in range(cols):
                k=j*(cols+1)+i;l=k+cols+1
                faces.extend(((k,l,k+1),(k+1,l,l+1)))
        emit("bottom",mat,p,faces,w)
    # The illustration uses burgundy tiered underskirts, not a narrow flat bell.
    # Keep layered folds pronounced toward the hem for readable front depth.
    # Three overlapping flounced tiers, with recessed dark returns.
    for tier in range(3):
        start=(.03,.35,.67)[tier]
        end=(.43,.75,1.04)[tier]
        def ruffle(v,q):
            t=v*math.tau
            u=start+(end-start)*q
            x,y,z=profile(t,u,.012+.022*q*q)
            y+=.023*q*q*math.cos(12*t)
            return t,y,(x,y,z)
        patch("VelvetWine",12,96,ruffle)
        def lip(v,q):
            t=v*math.tau
            x,y,z=ruffle(v,1.)[2]
            y-=.018*q
            return t,y,(x-.009*q*math.cos(t),y,z-.009*q*math.sin(t))
        patch("VelvetShadow",3,96,lip)
    # Open front exposes all three ruffles. Curved scallops form continuous
    # fabric rather than disconnected spear-shaped planar panels.
    def outer(v,q,offset=.046):
        opening=.34+.47*q
        t=-math.pi/2+opening+v*(math.tau-2*opening)
        scallop=.5+.5*math.cos(v*math.tau*7)
        u=q*(.80+.16*scallop)
        x,y,z=profile(t,u,offset*q+.006)
        return t,y,(x,y,z)
    patch("BodiceBlack",32,112,outer)
    patch("AntiqueGold",3,112,lambda v,q:outer(v,.976+.024*q,.049))
    # A second parallel gold stitch reads as embroidered cloth rather than flat panels.
    patch("GoldHighlight",2,112,lambda v,q:outer(v,.930+.015*q,.052))
    for edge in (0.,1.):
        patch("AntiqueGold",32,3,lambda v,q:outer((.008*v if edge==0 else 1.-.008*v),q,.049))
    # Gold embroidered fleur motifs following the curved skirt surface.
    for center in (.10,.23,.36,.50,.64,.77,.90):
        for side in (-1.,1.):
            patch("GoldHighlight",12,2,lambda v,q:outer(center+side*.026*math.sin(q*math.pi)+.002*(v-.5),.72+.20*q,.050))
        patch("AntiqueGold",12,2,lambda v,q:outer(center+.002*(v-.5),.66+.27*q,.050))
    # Short pointed peplum over the full overskirt.
    def peplum(v,q):
        t=v*math.tau
        u=q*(.25+.10*(.5+.5*math.cos(6*t)))
        x,y,z=profile(t,u,.026+.024*q)
        return t,y,(x,y,z)
    patch("VelvetShadow",14,96,peplum)
    patch("AntiqueGold",3,96,lambda v,q:peplum(v,.95+.05*q))
    for slot in ("top","bottom"):
        add_mesh("WardrobeVampire"+("Top" if slot=="top" else "Bottom"),
                 [primitive for items in surfaces[slot].values() for primitive in items])
    print("VAMPIRE_DRESS_GENERATED",sum(map(len,surfaces["top"].values())),
          sum(map(len,surfaces["bottom"].values())),"hem",hem)

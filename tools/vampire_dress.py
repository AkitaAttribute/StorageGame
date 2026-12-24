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
    "CapePlum": (.045,.006,.017,1),
    "CorsetWine": (.082,.007,.025,1),
    "WineFold": (.19,.018,.045,1),
    "GoldFiligree": (.71,.46,.22,1),
}

def add_vampire_dress(doc, read, accessor, add_mesh, target_joint,
                      target_human, target_rest, hips, skirt_waist, skirt_primitive, fit_radius=None, neck_radius=None, neck_y=None):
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
    def fitted(t,y,rx,rz):
        fallback=math.hypot(rx*math.cos(t),rz*math.sin(t))
        r=fit_radius(y,math.cos(t),math.sin(t)) if fit_radius else 0.
        return max(fallback, min(r+.006, fallback+.025)) if r>0.025 else fallback
    def ring(slot,material,levels,sides=64,phase=0.):
        # level = (height, x radius, z radius, scallop radius, petals, weights)
        verts=[];bones=[];uv=[];faces=[]
        for j,(y,rx,rz,teeth,petals,w) in enumerate(levels):
            for i in range(sides+1):
                t=2*math.pi*(i%sides)/sides+phase
                spike=teeth*max(0.,math.cos((t-phase)*petals))**8
                scale=1.+spike
                dx,dz=chest_shift(y) if slot=="top" else (0.,0.)
                if fit_radius and slot=="top":
                    r=fitted(t,y,rx,rz)
                    if material=="BlackLace" and neck_radius and neck_y is not None:
                        y_neck=neck_y-.012 if j==0 else neck_y+.008
                        measured=neck_radius(y_neck,math.cos(t),math.sin(t))
                        r=measured+.004 if measured>.015 else .045
                        yy=y_neck
                    else:
                        yy=y
                        if material=="AntiqueGold": r+=.002
                    verts.append((x0+r*math.cos(t),yy,z0+r*math.sin(t)))
                    bones.append(w);uv.append((i/sides,j/max(1,len(levels)-1)))
                    continue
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
        (skirt_waist-.02,.132,.108,0.,1,waist(skirt_waist)),
        (skirt_waist+.15,.097,.079,0.,1,waist(skirt_waist+.15)),
        (bust,.145,.108,0.,1,{chest:.86,spine:.14}),
        (bust+.036,.125,.091,0.,1,{chest:1.})],48)
    # A narrow, fitted front corset panel replaces the former full red tube.
    # It follows the body ellipse, including the taper toward the waist.
    corset_sections=[
        (skirt_waist+.002,.129,.112,waist(skirt_waist)),
        (skirt_waist+.128,.103,.090,{spine:.72,pelvis:.28}),
        (bust-.025,.131,.111,{chest:.88,spine:.12})]
    cverts=[];cweights=[];cfaces=[]
    for y,rx,rz,weights in corset_sections:
        dx,dz=chest_shift(y)
        for k in range(41):
            t=-math.pi/2+(k/40-.5)*1.03
            if fit_radius:
                r=fitted(t,y,rx,rz)+.003
                cverts.append((x0+r*math.cos(t),y,z0+r*math.sin(t)))
            else:
                cverts.append((x0+dx+rx*math.cos(t),y,z0+dz+rz*math.sin(t)-.003))
            cweights.append(weights)
    for row in range(2):
        for k in range(40):
            a=row*41+k;b=a+41
            cfaces.extend(((a,b,a+1),(a+1,b,b+1)))
    emit("top","CorsetWine",cverts,cfaces,cweights)
    # Overlap the skirt waist instead of leaving the original pale seam exposed.
    ring("top","BodiceBlack",[
        (skirt_waist-.055,.139,.117,0.,1,{pelvis:1.}),
        (skirt_waist+.025,.136,.115,0.,1,waist(skirt_waist+.025))],64)
    ring("top","AntiqueGold",[
        (skirt_waist-.052,.1395,.1175,0.,1,{pelvis:1.}),
        (skirt_waist-.045,.140,.118,0.,1,{pelvis:1.})],64)
    # Remove former full-circumference horizontal gold bands: the reference
    # is a laced corset, with gold only at its front seams and neckline.
    ribbon("top","AntiqueGold",[(x0-.087,skirt_waist+.003,z0-.109),
                                (x0-.065,bust-.018,z0-.119)],.012,{spine:.72,pelvis:.28})
    ribbon("top","AntiqueGold",[(x0+.087,skirt_waist+.003,z0-.109),
                                (x0+.065,bust-.018,z0-.119)],.012,{spine:.72,pelvis:.28})
    front=(chest_z+z0)*.5-.113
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
        ribbon("top","GoldFiligree",[(a,y,front-.019),(b,y+.027,front-.019)],.007,{spine:.7,pelvis:.3})
    ring("top","BlackLace",[(bust+.017,.130,.096,0.,1,{chest:1.}),
                            (bust+.054,.108,.082,0.,1,{chest:1.})],48)
    # A fitted breastbone gem, rather than a floating disk in front of the chest.
    brooch("top","AntiqueGold",chest_x,bust+.018,chest_z-.097,.029,.034,chest)
    brooch("top","GarnetGem",chest_x,bust+.018,chest_z-.107,.020,.024,chest)
    # Fitted pointed shoulder pauldrons, lace cuffs, and cape fins.
    for i,side in enumerate((-1,1)):
        arm=upper[i]
        side=-1 if target_rest[arm][12]<x0 else 1
        bx=target_rest[arm][12]
        ay=target_rest[arm][13]-.04
        az=target_rest[arm][14]
        paul=[(bx,ay+.025,az-.017),
              (bx+side*.040,ay+.042,az),
              (bx+side*.045,ay-.052,az+.014),
              (bx+side*.065,ay-.060,az+.004)]
        emit("top","BodiceBlack",paul,[(0,1,2),(0,2,3)],[{arm:1.}]*4)
        ribbon("top","AntiqueGold",paul[:3],.012,{arm:1.})
        brooch("top","GarnetGem",bx+side*.068,ay+.012,az-.028,.018,.026,arm)
        fore=forearms[i]
        hand=joint[human["leftHand" if i==0 else "rightHand"]]
        # Skinned, tapered full sleeves along the existing upper/lower arm chain.
        control=[target_rest[j][12:15] for j in (arm,fore,hand)]
        sleeve_vertices=[];sleeve_bones=[];sleeve_faces=[]
        for row,(p,radius) in enumerate(zip(control,(.054,.043,.065))):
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
        for layer in range(3):
            for k in range(25):
                angle=(k%24)*math.pi/12
                tooth=(.10 if layer else 0.)*max(0.,math.cos(12*angle))**8
                radius=(.065,.074,.085)[layer]*(1.+tooth)
                cuff.append((cx+radius*math.cos(angle),cy-layer*.022,cz+radius*math.sin(angle)))
                weights.append({fore:1.})
        for layer in range(2):
            for k in range(24):
                a=layer*25+k;b=a+25
                faces.extend(((a,b,a+1),(a+1,b,b+1)))
        emit("top","IvoryLace",cuff,faces,weights)
        # Bat-wing cape: tapered from the shoulder, with two distinct lower
        # teeth and recessed notches. Retain original torso/hip skin and make
        # the trailing points follow the hips rather than rigid chest motion.
        fin=[(x0+side*.130,bust+.005,z0+.107),
             (x0+side*.220,bust-.145,z0+.155),
             (x0+side*.310,skirt_waist-.240,z0+.210),
             (x0+side*.355,hem-.055,z0+.195),
             (x0+side*.275,hem+.135,z0+.205),
             (x0+side*.245,hem-.035,z0+.210),
             (x0+side*.185,skirt_waist-.235,z0+.145)]
        finweights=[{chest:1.},{chest:.78,pelvis:.22},
                    {chest:.34,pelvis:.66},{pelvis:1.},
                    {pelvis:1.},{pelvis:1.},{chest:.18,pelvis:.82}]
        emit("top","CapePlum",fin,
             [(0,k,k+1) for k in range(1,len(fin)-1)],finweights)
        ribbon("top","AntiqueGold",fin[:4],.007,{chest:.5,pelvis:.5})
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
        flare=max(0.,min(1.,u))**1.12
        rx=.125+.215*flare
        rz=.108+.155*flare
        fold=(.009+.022*u)*math.cos(12*t)+.010*u*math.cos(6*t)
        if fit_radius:
            measured=fitted(t,skirt_waist,.125,.108)
            blend=max(0.,1.-u*3.)
            delta=(measured-math.hypot(.125*math.cos(t),.108*math.sin(t)))*blend
            rx+=delta;rz+=delta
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
    # Use a dark foundation skirt. Burgundy is confined to the front inverted
    # wedge, not projected as full-width horizontal stripes around the body.
    patch("VelvetShadow",30,112,
          lambda v,q:(v*math.tau,profile(v*math.tau,q)[1],profile(v*math.tau,q,.008)))
    patch("BlackLace",3,112,
          lambda v,q:(v*math.tau,profile(v*math.tau,.973+.027*q)[1],
                      profile(v*math.tau,.973+.027*q,.013)))
    # The illustration uses burgundy tiered underskirts, not a narrow flat bell.
    # Keep layered folds pronounced toward the hem for readable front depth.
    # Three overlapping front-only gathered burgundy underskirt layers.
    # The deep side/back foundation remains black. The front inlet becomes
    # progressively wider toward the pointed skirt hem.
    def inset(v,q,start,end,offset=.018):
        u=start+(end-start)*q
        span=.26+.64*max(0.,min(1.,u))
        t=-math.pi/2+(v*2.-1.)*span
        x,y,z=profile(t,u,offset+.026*q*q)
        y+=.022*q*q*math.cos(15*t)+.007*q*q*math.sin(32*t)
        return t,y,(x,y,z)
    for tier,(start,end) in enumerate(((.005,.46),(.32,.79),(.63,1.04))):
        patch("VelvetWine",16,92,
              lambda v,q,a=start,b=end:inset(v,q,a,b))
        # Pleat seams are vertical curves on the *same* deforming fabric.
        for k in range(1,11):
            v=k/11.
            patch("WineFold",14,2,
                  lambda w,q,v=v,a=start,b=end:inset(v+.0027*(w-.5),q,a,b,.048))
        def lip(v,q,a=start,b=end):
            t,y,(x,_,z)=inset(v,1.,a,b)
            y-=.018*q
            return t,y,(x-.009*q*math.cos(t),y,z-.009*q*math.sin(t))
        patch("VelvetShadow",3,92,lip)
    # Continuous side and rear panels with an actual open front. Seven
    # scalloped pointed hems are cut into each side's curved boundary.
    # The edge elevation is *geometry*, not an isolated spear-like strip.
    def outer(v,q,offset=.034):
        opening=.12+.69*q
        t=-math.pi/2+opening+v*(math.tau-2*opening)
        scallop=.5+.5*math.cos(14*math.pi*v)
        u=q*(.71+.28*scallop)
        x,y,z=profile(t,u,offset*q+.014)
        return t,y,(x,y,z)
    patch("BodiceBlack",34,144,outer)
    patch("AntiqueGold",3,144,
          lambda v,q:outer(v,.977+.023*q,.039))
    patch("GoldHighlight",2,144,
          lambda v,q:outer(v,.928+.014*q,.041))
    # Seam bindings follow the curved front opening and remain attached to
    # the same skinned surface as the black panel.
    for edge in (0.,1.):
        patch("AntiqueGold",34,3,
              lambda v,q,edge=edge:outer(.004*v if edge==0. else 1.-.004*v,q,.041))
    # Embroidered gold vines, paired leaves, and tapered fleur motifs.
    # Paint as very thin raised meshes on the surface rather than flat
    # horizontal bands. Both front-facing panels receive their own pattern.
    for center in (.07,.16,.25,.35,.65,.75,.84,.93):
        patch("GoldFiligree",26,2,
              lambda w,q,c=center:outer(c+.009*(w-.5)+.014*math.sin(q*math.pi*2),
                                         .64+.26*q,.046))
        for side in (-1.,1.):
            patch("AntiqueGold",12,2,
                  lambda w,q,c=center,s=side:outer(c+s*.032*math.sin(q*math.pi)+.009*(w-.5),
                                                    .70+.19*q,.047))
            patch("GoldFiligree",8,2,
                  lambda w,q,c=center,s=side:outer(c+s*(.009+.018*q)+.009*(w-.5),
                                                    .79+.10*math.sin(q*math.pi),.048))
    # Readable gold leaf scrollwork framing each open front panel.
    # Material is supported by the panel surface, not freestanding texturing.
    for center in (.055,.16,.84,.945):
        for handed in (-1.,1.):
            patch("GoldFiligree",24,3,
                  lambda w,q,c=center,h=handed:outer(c+.005*(w-.5)+h*.022*math.sin(q*math.pi),
                                                      .50+.30*q,.058))
            patch("AntiqueGold",13,3,
                  lambda w,q,c=center,h=handed:outer(c+h*(.012+.025*q)+.005*(w-.5),
                                                      .68+.13*math.sin(q*math.pi),.059))
    # Short pointed waist flaps; exclude the front center so the inset
    # remains visible above its top ruffle.
    def peplum(v,q):
        t=-math.pi/2+.54+v*(math.tau-1.08)
        petal=.5+.5*math.cos(12*math.pi*v)
        u=q*(.13+.18*petal)
        x,y,z=profile(t,u,.016+.016*q)
        return t,y,(x,y,z)
    patch("VelvetShadow",12,112,peplum)
    patch("AntiqueGold",3,112,
          lambda v,q:peplum(v,.965+.035*q))
    for slot in ("top","bottom"):
        add_mesh("WardrobeVampire"+("Top" if slot=="top" else "Bottom"),
                 [primitive for items in surfaces[slot].values() for primitive in items])
    print("VAMPIRE_DRESS_GENERATED",sum(map(len,surfaces["top"].values())),
          sum(map(len,surfaces["bottom"].values())),"hem",hem)

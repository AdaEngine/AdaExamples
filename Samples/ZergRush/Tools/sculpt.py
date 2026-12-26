"""Zerg Rush, Iron Choir. Blender 5 authoring and GPU mesh export.

Run with blender -b --factory-startup --python-exit-code 1 --python Tools/sculpt.py.
The tool only edits Blender's factory scene. Runtime uses Y up, Z forward.
Group 7 is the rotary barrel cluster. Groups 13..18 drive the linked rounds,
lid, bolt handle, foregrip, needle and support arm. The four animated GLBs are
imported into the source scene, always preserving the supplied rigs and clips.
"""
import bpy
import math
import os
import random
import struct
from math import sin, cos, pi, tau
from mathutils import Vector as V, Matrix
from mathutils.bvhtree import BVHTree
from pathlib import Path

root = Path(__file__).resolve().parents[1]
preview = os.environ.get("IRONCHOIR_PREVIEW", "")
export = root / (".local/sculpt-preview" if preview else "Assets")
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
bpy.context.preferences.filepaths.save_version = 0

def iron(r, g, b):
    return (3, r, g, b)

def hide(r, g, b):
    return (5, r, g, b)

steel = iron(.32, .36, .38)
rubber = hide(.038, .046, .051)
dark = iron(.091, .105, .121)
black = hide(.012, .012, .013)
alloy = iron(.58, .63, .67)
gold = iron(.76, .387, .076)
copper = iron(.51, .16, .038)
paint = iron(.67, .092, .019)
patina = iron(.18, .24, .225)
oxide = (4, .45, .2, .07)
bone = hide(.515, .384, .202)
ivory = hide(.684, .553, .353)
horn = hide(.175, .104, .068)
chitin = hide(.091, .067, .055)
sinew = hide(.385, .084, .046)
fire = (6, 1, .063, .004)
hot = (6, 1, .52, .085)
eye = (6, 1, .88, .37)
blue = (6, .03, .76, 1)

materials = {}
parts = []
part = 0
group = "Anatomy"
collection = None

def begin(name):
    global collection
    collection = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(collection)
    random.seed(173 + sum(map(ord, name)))

def mesh(points, faces, mat, smooth=True, bevel=0, reverse=False):
    data = bpy.data.meshes.new(group)
    data.from_pydata([(p[0], p[2], p[1]) for p in points], [],
                     [tuple(reversed(f)) for f in faces] if reverse else faces)
    data.update()
    if mat not in materials:
        material = bpy.data.materials.new("Foundry %02d" % len(materials))
        material.diffuse_color = (*mat[1:], 1)
        if material.node_tree is None:
            material.use_nodes = True
        node = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        node.inputs["Base Color"].default_value = (*mat[1:], 1)
        node.inputs["Metallic"].default_value = .73 if mat[0] in (3,4) else 0
        node.inputs["Roughness"].default_value = .38 if mat[0] == 3 else .6
        if mat[0] == 6:
            node.inputs["Emission Color"].default_value = (*mat[1:], 1)
            node.inputs["Emission Strength"].default_value = 5
        materials[mat] = material
    data.materials.append(materials[mat])
    obj = bpy.data.objects.new(group, data)
    obj["runtime_pose"] = part
    collection.objects.link(obj)
    if bevel:
        modifier = obj.modifiers.new("Machined chamfer","BEVEL")
        modifier.width = bevel
        modifier.segments = 2 if bevel > .0016 else 1
        modifier.harden_normals = True
    if smooth:
        for f in data.polygons:
            f.use_smooth = True
    parts.append((obj,mat,part))

def block(c, size, mat, b=.002, angle=0, axis="Z"):
    r = Matrix.Rotation(angle,3,axis)
    pts = [V(c)+r@V((x*size[0]/2,y*size[1]/2,z*size[2]/2))
           for z in (-1,1) for x,y in [(-1,-1),(1,-1),(1,1),(-1,1)]]
    mesh(pts, [(0,1,2,3),(7,6,5,4)]+[(k,(k+4),(k+1)%4+4,(k+1)%4) for k in range(4)],
         mat,False,min(b,min(size)*.37))

def ribs(n, count):
    faces = [tuple(range(n)), tuple(reversed(range((count-1)*n,count*n)))]
    for j in range(1,count):
        for i in range(n):
            k = j*n+i
            l = j*n+(i+1)%n
            faces.append((k-n,k,l,l-n))
    return faces

def tube(path, radius, mat, n=10, smooth=True, ridge=0, axis=None):
    points = []
    tangent = V(axis) if axis else None
    for j,p in enumerate(path):
        c = V(p)
        d = (V(path[min(j+1,len(path)-1)])-V(path[max(0,j-1)])).normalized()
        if tangent is None or abs(d.dot(tangent)) > .999:
            tangent = d.orthogonal().normalized()
        v = d.cross(tangent).normalized()
        tangent = v.cross(d).normalized()
        r = radius[j]
        w,h = r if isinstance(r,tuple) else (r,r)
        for i in range(n):
            a = tau*i/n
            points.append(c+(tangent*cos(a)*w+v*sin(a)*h)*(1+ridge*(i%2)))
    mesh(points,ribs(n,len(path)),mat,smooth)

def pipe(a,b,r,mat,n=12,chamfer=True):
    v = V(b)-V(a)
    cut = v.normalized()*min(.07*r,.14*v.length)
    if chamfer:
        tube([a,V(a)+cut,V(b)-cut,b],[r*.92,r,r,r*.92],mat,n)
    else:
        tube([a,b],[r,r],mat,n,False)

def spindle(a,b,thick,mat,n=9):
    d = V(b)-V(a)
    tube([V(a)+d*t for t in (0,.18,.43,.72,1)],
         [thick*k for k in (.16,.73,1,.89,.13)],mat,n)

def ball(c,s,mat,a=0,n=12,m=7):
    points = []
    for j in range(m+1):
        p = pi*(j/m-.5)*.964
        for i in range(n):
            x = s[0]*cos(p)*sin(tau*i/n)
            y = s[1]*sin(p)
            points.append((c[0]+x*cos(a)-y*sin(a),c[1]+y*cos(a)+x*sin(a),c[2]+s[2]*cos(p)*cos(tau*i/n)))
    mesh(points,ribs(n,m+1),mat)

def loft(rows,mat,n=14,edge=1):
    """Rows are (height, halfwidth, depth, centerZ [, centerX])."""
    points = []
    for row in rows:
        y,w,d,z,*shift = row
        x = shift[0] if shift else 0
        for j in range(n):
            a = tau*j/n
            si,co = sin(a),cos(a)
            points.append((x+w*math.copysign(abs(si)**edge,si),y,z+d*math.copysign(abs(co)**edge,co)))
    mesh(points,ribs(n,len(rows)),mat)

def plate(points, mat, depth=.01, b=0):
    """Convex embossed plate facing the camera, with bevelled perimeter."""
    p = [V(a) for a in points]
    n = len(p)
    normal = (p[1]-p[0]).cross(p[2]-p[1])
    if normal.z < 0:
        p.reverse()
    if b:
        mesh(p+[v+V((0,0,depth)) for v in p],ribs(n,2),mat,False,b)
    else:
        center = sum(p,V((0,0,0)))/n
        center.z -= depth
        mesh(p+[center],[(i,(i+1)%n,n) for i in range(n)],mat,False)

def blade(a,b,c,r,mat,n=8,count=6,flute=.1):
    path=[];rr=[]
    for i in range(count):
        t=i/(count-1)
        path.append(V(a)*(1-t)**2+V(b)*2*t*(1-t)+V(c)*t*t)
        rr.append(r*(1-t)**.81*(.94+.06*(i%2))+.00045)
    tube(path,rr,mat,n,True,flute)

def arc(a,b,c,d,steps=13):
    return [V(a)*(1-u)**3+V(b)*3*u*(1-u)**2+V(c)*3*u*u*(1-u)+V(d)*u**3
            for u in (j/(steps-1) for j in range(steps))]

def tube_arc(a,b,c,d,r,mat,n=8,steps=11):
    path=arc(a,b,c,d,steps)
    tube(path,[r]*steps,mat,n)

def bake(vertices,indices):
    """Bake a short hemisphere cone per corner, plus bright metal edges."""
    positions = [V(v[:3]) for v in vertices]
    faces = [indices[i:i+3] for i in range(0,len(indices),3)]
    tree = BVHTree.FromPolygons(positions,faces,all_triangles=True)
    distance = .104
    rays = 12 if preview else 20
    hemi = []
    for i in range(rays):
        r = math.sqrt((i+.5)/rays)
        hemi.append((cos(i*2.39996)*r,sin(i*2.39996)*r,math.sqrt(1-r*r)))
    for i,row in enumerate(vertices):
        if row[3]==6: continue
        p = positions[i]
        n = V(row[4:7])
        u = n.orthogonal().normalized()
        v = n.cross(u)
        pos = p+n*(distance*.0037)
        shaded = 0
        for a,b,c in hemi:
            hit = tree.ray_cast(pos,u*a+v*b+n*c,distance)[3]
            if hit is not None:
                shaded += (1-hit/distance)**.7
        ao = max(.13,1-shaded/rays)**1.2
        scale=110
        x,y,z = p*scale
        fracture = abs(sin(x*.35+y+z+sin(x*1.64))*cos(y*1.47+z))
        patina = .92+.13*sin(x*1.54+cos(y))+.111*cos(z*2.34+y)+random.uniform(-.104,.094)
        patina *= 1-min(.36,max(0,fracture-.78)*1.76)
        wear = row[11] if row[3]==3 else 0
        for j in range(8,11):
            row[j] = max(.001,(row[j]+wear)*ao*patina)
        row[11] = 1

def save(name,offset):
    dg=bpy.context.evaluated_depsgraph_get()
    vertices=[];indices=[]
    for o,m,g in parts:
        ev=o.evaluated_get(dg)
        me=ev.to_mesh()
        me.calc_loop_triangles()
        cache={}
        for t in me.loop_triangles:
            if t.area < 1e-12: continue
            for i in t.loops:
                v=me.vertices[me.loops[i].vertex_index]
                p=v.co
                n=me.corner_normals[i].vector
                # On tight joint turns a smoothed corner can fold through the facet.
                if n.length_squared < .8 or n.dot(t.normal) < .02:
                    n = t.normal
                key=(v.index,round(n.x,3),round(n.y,3),round(n.z,3))
                if key not in cache:
                    cache[key]=len(vertices)
                    # Preserve a sliver of bare metal on polished arrises.
                    wear = 0
                    if m[0]==3 and o.modifiers:
                        alignment = max(abs(n.x),abs(n.y),abs(n.z))
                        wear = max(0,.964-alignment)*random.uniform(.32,.68)
                    vertices.append([p.x,p.z,p.y,m[0],n.x,n.z,n.y,g,*m[1:],wear])
                indices.append(cache[key])
        ev.to_mesh_clear()
        o.location.x += offset
    bake(vertices,indices)
    filename = export/(name+".mesh")
    temp = export/(name+".mesh.part")
    with temp.open("wb") as stream:
        stream.write(struct.pack("<II",len(vertices),len(indices)))
        for v in vertices:
            stream.write(struct.pack("<12f",*v))
        stream.write(struct.pack("<%dI"%len(indices),*indices))
    temp.replace(filename)
    print(name,len(vertices),"vertices,",len(indices)//3,"triangles",flush=True)
    parts.clear()


def boxplate(path,y,thickness,mat,b=.0015):
    """Machine an outline in the XZ plane and pull it downward."""
    p=[V((x,y,z)) for x,z in path]
    if (p[1]-p[0]).cross(p[2]-p[1]).y>0:
        p.reverse()
    mesh(p+[v-V((0,thickness,0)) for v in p],ribs(len(p),2),mat,False,b)

def hexbolt(p,axis,r,metal=alloy):
    p=V(p)
    axis=V(axis).normalized()*r
    pipe(p-axis*.55,p,1.31*r,dark,10,False)
    pipe(p-axis*.32,p+axis*.14,r,metal,8)
    pipe(p+axis*.076,p+axis*.17,r*.51,black,6,False)

def edge(c,n,t,length,w=.00065,count=4):
    """Short scuffs along worn edges, cut as slivers of exposed metal."""
    v=V(t).normalized()
    u=V(n).normalized().cross(v)
    for i in range(count):
        p=V(c)+v*random.uniform(0,length)
        q=p+u*(random.uniform(-1,1)*w)
        end=q+v*random.uniform(.002,.021)
        width=u*random.uniform(w*.2,w)
        mesh([p,q+width,end,q-width],[(0,1,2),(0,2,3)],alloy,False)

def aperture(center,profile,mat,n=36):
    """Revolve a chamfered section around a local barrel axis."""
    pts=[]
    faces=[]
    for r,z in profile:
        for i in range(n):
            a=tau*i/n
            pts.append(V(center)+V((r*cos(a),r*sin(a),z)))
    for j in range(len(profile)):
        k=(j+1)%len(profile)
        for i in range(n):
            l=(i+1)%n
            faces.append((j*n+i,k*n+i,k*n+l,j*n+l))
    mesh(pts,faces,mat,True)

def drum():
    global part,group
    group="Rotary barrel"
    part=7
    for i in range(6):
        a=tau*i/6
        x,y=.064*cos(a),.064*sin(a)
        pipe((x,y,.534),(x,y,.987),.0285,dark,16)
        for z,r,h,mat in [(.569,.0298,.052,steel),(.606,.032,.011,dark),(.675,.0301,.027,steel),
                          (.716,.0296,.022,iron(.41,.437,.447)),(.789,.0305,.024,steel),
                          (.961,.032,.032,dark),(.991,.029,.029,steel)]:
            pipe((x,y,z),(x,y,z+h),r,mat,12)
        for j in range(6):
            z=.739+.007*j
            pipe((x,y,z),(x,y,z+.004),.0293,black if j%2 else copper,10,False)
    for z in [.619,.83,.917]:
        pipe((0,0,z),(0,0,z+.041),.099,dark,24)
        for dz in [0,.031]:
            pipe((0,0,z+dz),(0,0,z+dz+.011),.103,steel,28)
        pipe((0,0,z+.011),(0,0,z+.03),.101,paint if z==.83 else dark,28)
        for i in range(6):
            a=tau*(i+.5)/6
            block((.099*cos(a),.099*sin(a),z+.021),(.014,.028,.049),dark,.002,a)
            pipe((.092*cos(a),.092*sin(a),z-.009),(.092*cos(a),.092*sin(a),z),.007,alloy,6,False)
    part=0

def twin():
    global group,part
    group="Breach jackets"
    for s in [-1,1]:
        x=s*.059
        pipe((x,0,.487),(x,0,.955),.062,steel,22)
        for z,rad,length,mat in [(.485,.068,.07,copper),(.551,.065,.037,black),(.77,.066,.059,dark),
                                 (.842,.068,.041,gold),(.903,.072,.036,steel),(.949,.064,.03,dark)]:
            pipe((x,0,z),(x,0,z+length),rad,mat,24)
        for j in range(11):
            z=.567+.0178*j
            pipe((x,0,z),(x,0,z+.009),.069,dark,18)
            if j%4==0:
                pipe((x,0,z+.01),(x,0,z+.012),.0628,blue,16,False)
        for j in range(5):
            z=.793+.022*j
            block((x,.065,z),(.054,.008,.01),black,.001)
        tube_arc((x,.014,.528),(s*.174,.014,.603),(s*.117,.026,.713),(s*.115,.021,.832),
                 .011,copper,9)
        block((s*.062,.073,.674),(.024,.015,.39),steel,.002)
    # A rigid guide stays on the jackets. The polished return rods slide
    # through the guides with the pump shoe and the support hand.
    block((0,.062,.77),(.039,.032,.397),rubber,.004)
    for s in (-1,1):
        x=s*.03
        pipe((x,.081,.585),(x,.081,.962),.007,alloy,10)
        for z in (.588,.925):
            block((x,.075,z),(.024,.03,.024),dark,.003)
            hexbolt((x,.091,z),(0,1,0),.0035)
        for i in range(5):
            z=.611+i*.018
            block((s*.062,.082,z),(.015,.003,.006),copper,.0006)
    group="Recoil shoe"
    part=16
    block((0,-.077,.683),(.231,.078,.22),dark,.013)
    for i in range(5):
        block((0,-.085,.59+i*.034),(.238,.067,.017),copper,.002)
    boxplate([(-.041,.712),(-.022,.679),(.022,.679),(.041,.712),(.041,.842),
              (.023,.884),(-.023,.884),(-.041,.842)],.105,.026,dark,.004)
    block((0,.104,.774),(.024,.007,.172),steel,.0015)
    block((0,.108,.774),(.011,.004,.161),blue,.001)
    for s in (-1,1):
        for z in (.713,.825):
            pipe((s*.03,.081,z-.026),(s*.03,.081,z+.031),.012,copper,12)
            hexbolt((s*.025,.106,z),(0,1,0),.005)
        for j in range(5):
            block((s*.026,.106,.742+.014*j),(.018,.006,.007),steel,.001,-s*.44,"Y")
        # Side stirrups connect the top shoe to the grip below the barrels.
        tube([(s*.038,.087,.729),(s*.101,.074,.729),(s*.151,.034,.729),
              (s*.152,-.036,.729),(s*.107,-.085,.729)],[(.016,.01)]*5,steel,8,False,axis=(0,0,1))
        hexbolt((s*.159,-.008,.729),(s,0,0),.008)
    part=0

def glove(heavy):
    global group,part
    group="Support gauntlet"
    part=16 if heavy else 18
    # The wrist sits below the foregrip. The thumb and four plates read in profile.
    path=[(-.481,-.221,.133),(-.37,-.203,.232),(-.293,-.169,.351),(-.232,-.121,.449),(-.174,-.089,.507)]
    tube(path,[.105,.096,.092,.078,.063],rubber,14)
    pipe((-.368,-.205,.232),(-.255,-.137,.408),.101,dark,16)
    pipe((-.268,-.142,.389),(-.251,-.132,.41),.102,steel,16)
    pipe((-.252,-.133,.409),(-.243,-.13,.424),.097,paint if not heavy else copper,16)
    pipe((-.246,-.127,.422),(-.233,-.115,.45),.087,dark,16)
    # Stitched cuff, tension bands and captive stud on the outside of the wrist.
    wrist=V((-.255,-.137,.408))
    axis=(wrist-V((-.368,-.205,.232))).normalized()
    seam=V((0,1,0))
    seam=(seam-axis*axis.dot(seam)).normalized()
    across=seam.cross(axis)
    for d in (.014,.044,.095):
        c=wrist-axis*d
        pipe(c-axis*.003,c+axis*.003,.1025,rubber,20,False)
    for j in range(10):
        d=-.21-.115*j
        normal=seam*cos(d)+across*sin(d)
        p=wrist+normal*.1025-axis*.034
        pipe(p-across*.002,p+across*.002,.0012,steel,5,False)
    hexbolt(wrist+seam*.106-axis*.068,seam,.009)
    ball((-.151,-.068,.546),(.097,.084,.112),rubber,-.12)
    block((-.218,-.044,.5),(.041,.122,.113),dark,.014,-.23)
    for i in range(4):
        z=.466+.037*i
        x=-.154+.005*i
        y=.021-.004*i
        path=[(x-.056,-.096,z),(x-.043,-.043,z-.002),(x-.026,y-.014,z),
              (x,y+.012,z+.013),(x+.034,y+.024,z+.016),(x+.059,y+.01,z+.014)]
        tube(path,[.022,.025,.023,.02,.018,.014],rubber,10)
        block((x-.046,-.016,z-.006),(.016,.043,.033),dark,.005,-.32)
        block((x-.019,y+.011,z-.001),(.038,.012,.033),iron(.14,.155,.168),.004,.76)
        pipe((x-.019,y+.019,z-.002),(x-.013,y+.015,z+.003),.003,steel,7,False)
        for j in range(3):
            block((x-.012+j*.006,y+.022+j*.003,z+.002),(.002,.003,.022),rubber,.0004,.63)
        block((x+.017,y+.04,z+.013),(.025,.01,.03),dark,.002,.21)
    path=[(-.213,-.06,.464),(-.2,-.051,.439),(-.187,-.036,.423),(-.177,-.027,.417),
          (-.168,-.019,.411),(-.151,-.006,.403),(-.141,.003,.4),(-.131,.009,.399),
          (-.121,.013,.399),(-.108,.021,.401),(-.091,.028,.405)]
    tube(path,[.04,.042,.039,.037,.039,.033,.031,.033,.031,.029,.019],rubber,14)
    for k in (3,6,8):
        c=V(path[k])
        axis=(V(path[k+1])-V(path[k-1])).normalized()
        pipe(c-axis*.002,c+axis*.002,.04 if k==3 else .0332,black,14,False)
    block((-.188,-.029,.388),(.037,.045,.02),iron(.14,.155,.168),.006,.71)
    block((-.155,.001,.377),(.039,.032,.016),dark,.005,.63)
    for i in range(3):
        block((-.162+.006*i,-.003+.004*i,.369),(.002,.021,.002),steel,0,.63)
    tube([(-.218,-.078,.422),(-.207,-.051,.406),(-.197,-.037,.394),(-.188,-.022,.388)],
         [.002,.002,.0018,.0016],patina,7)
    tube_arc((-.218,-.014,.455),(-.215,.024,.483),(-.211,.025,.507),(-.212,-.014,.541),
             .0021,steel,7)
    part=0

def feed():
    global group,part
    group="Belt channel"
    block((-.102,-.044,.294),(.122,.124,.168),dark,.013)
    block((-.109,.028,.311),(.091,.027,.154),rubber,.004)
    block((-.159,-.13,.305),(.125,.077,.156),steel,.009)
    block((-.161,-.11,.243),(.131,.072,.022),dark,.004)
    block((-.161,-.083,.243),(.126,.01,.024),paint,.001)
    # The pin, fixed cheeks and alternating lugs share the lid hinge axis.
    pipe((-.073,.07,.238),(-.073,.07,.39),.0063,steel)
    for z in (.25,.32,.377):
        pipe((-.073,.07,z-.01),(-.073,.07,z+.01),.009,dark)
    for z in (.246,.378):
        block((-.117,.056,z),(.092,.035,.01),steel,.002)
        block((-.15,.058,z),(.021,.021,.015),dark,.002)
        hexbolt((-.149,.061,z-.008),(0,0,-1),.0042)
    # Rail and feed roller are exposed as the lid opens.
    pipe((-.125,.031,.26),(-.125,.031,.367),.015,steel,16)
    for j in range(4):
        z=.268+.027*j
        pipe((-.125,.031,z),(-.125,.031,z+.007),.0165,dark)
    block((-.086,.046,.311),(.014,.021,.117),dark,.002)
    pipe((-.087,.058,.265),(-.087,.058,.36),.0042,steel,10)
    for z in (.264,.336):
        block((-.087,.057,z),(.014,.014,.013),copper,.002)
        hexbolt((-.087,.064,z),(0,1,0),.003,alloy)
    # Coiled pawl return spring behind the feed roller.
    coil=[(-.087+.006*cos(j*pi/4),.058+.006*sin(j*pi/4),.278+j*.00073)
          for j in range(65)]
    tube(coil,[.0015]*len(coil),alloy,5)
    group="Feed lid"
    part=14
    for z in (.269,.33):
        pipe((-.073,.07,z),(-.073,.07,z+.032),.0085,steel)
    block((-.117,.077,.312),(.084,.011,.142),dark,.004)
    boxplate([(-.15,.269),(-.141,.249),(-.095,.249),(-.086,.266),
              (-.086,.36),(-.095,.375),(-.145,.375),(-.15,.362)],.087,.008,steel,.002)
    for j in range(4):
        z=.29+j*.019
        block((-.115,.088,z),(.055,.007,.008),dark,.001)
        block((-.116,.071,z),(.056,.005,.006),rubber,.001)
    for z in (.26,.365):
        block((-.116,.071,z),(.067,.005,.011),dark,.001)
        for x in (-.141,-.093):
            hexbolt((x,.068,z),(0,-1,0),.0035)
    for x in [-.139,-.096]:
        for z in [.26,.363]:
            hexbolt((x,.088,z),(0,1,0),.0037,steel)
    block((-.117,.087,.273),(.048,.003,.012),paint,.001)
    for j in range(4):
        block((-.134+j*.011,.089,.273),(.006,.001,.012),dark,0,.4,"Y")
    group="Linked belt"
    part=13
    # A circular path with equal pitch lets the last feed frame match the
    # next one exactly. Both ends are concealed by the cheeks or the box.
    for i in range(10):
        a=.15+.284*i
        x=-.119-.096*sin(a)
        y=-.034+.096*cos(a)
        z=.268
        pipe((x,y,z-.007),(x,y,z+.077),.0118,gold,14)
        pipe((x,y,z-.008),(x,y,z-.003),.0123,copper,14)
        pipe((x,y,z-.011),(x,y,z-.009),.0058,steel,12,False)
        pipe((x,y,z-.012),(x,y,z-.011),.0031,black,10,False)
        pipe((x,y,z+.023),(x,y,z+.04),.0128,dark,12)
        pipe((x,y,z+.057),(x,y,z+.067),.0128,dark,12)
        tube([(x,y,z+.076),(x,y,z+.086),(x,y,z+.102)],[.0118,.008,.0009],copper,10)
        block((x-.011*sin(a),y+.011*cos(a),z+.046),(.024,.006,.016),steel,.001,a)
        block((x-.014*cos(a),y-.014*sin(a),z+.031),(.009,.01,.011),dark,.001,a)
        pipe((x,y,z-.007),(x,y,z-.005),.0127,gold,12,False)
    group="Drive feed"
    part=0
    tube_arc((-.081,.057,.161),(-.204,.086,.165),(-.182,.022,.253),
             (-.123,.042,.273),.009,rubber,10)
    pipe((-.078,.057,.161),(-.101,.061,.163),.013,steel,8,False)
    pipe((-.1,.061,.163),(-.11,.063,.165),.0108,copper,10)
    for j in range(4):
        x=-.113-.006*j
        pipe((x,.0635,.165+j*.002),(x-.003,.0636,.166+j*.002),.0104,dark,10,False)
    for i in range(5):
        block((-.16-i*.005,-.014,.196+.009*i),(.021,.124,.008),dark,.002,-.27)

def handle(heavy):
    global group,part
    group="Charging rail"
    # The slot ends just short of the hinge. The staggered stem keeps
    # the knob clear of the pressure gauge during a full 59 mm stroke.
    block((-.07,.087,.423),(.034,.012,.109),dark,.002)
    block((-.069,.093,.422),(.017,.003,.094),black,.0007)
    pipe((-.071,.095,.379),(-.071,.095,.466),.0048,alloy,9)
    for z in (.374,.469):
        block((-.07,.095,z),(.024,.012,.01),steel,.001)
        hexbolt((-.07,.102,z),(0,1,0),.0032,dark)
    group="Charging handle"
    part=15
    block((-.071,.101,.451),(.025,.018,.028),steel,.003)
    block((-.076,.116,.451),(.017,.036,.023),dark,.004,.31)
    pipe((-.081,.13,.451),(-.081,.157,.451),.014,steel,14)
    pipe((-.081,.128,.451),(-.081,.135,.451),.016,copper if heavy else paint,16)
    pipe((-.081,.135,.451),(-.081,.153,.451),.0165,dark,16)
    for i in range(3):
        y=.136+.0057*i
        pipe((-.081,y,.451),(-.081,y+.002,.451),.017,steel,16,False)
    hexbolt((-.081,.157,.451),(0,1,0),.007,dark)
    part=0

def sight(heavy):
    global group
    group="Range sight"
    # Fixed iron sight with an open centre, reinforced windage yoke and indexing wheel.
    block((0,.093,.226),(.124,.018,.073),dark,.004)
    for s in [-1,1]:
        block((s*.052,.129,.226),(.021,.074,.042),steel,.005,-s*.198)
        block((s*.055,.138,.222),(.014,.048,.045),dark,.003,-s*.186)
        block((s*.057,.144,.196),(.011,.033,.005),rubber,.001,-s*.17)
        pipe((s*.057,.149,.193),(s*.057,.149,.197),.0042,steel,12)
        pipe((s*.057,.149,.192),(s*.057,.149,.194),.0025,blue if heavy else hot,12)
        for j in range(3):
            block((s*(.053+.001*j),.127+.004*j,.193),(.008,.0012,.0014),dark,0,-s*.16)
        pipe((s*.045,.107,.223),(s*.067,.107,.223),.019,dark,14)
        pipe((s*.061,.107,.223),(s*.071,.107,.223),.013,steel,10)
        hexbolt((s*.073,.107,.223),(s,0,0),.006)
        block((s*.045,.121,.235),(.012,.036,.019),dark,.002,-s*.3)
    # Shouldered ghost-ring with a peep and tiny front tritium bead.
    if not heavy:
        aperture((0,.137,.25),[(.034,.005),(.032,.007),(.025,.007),(.024,.005),(.024,-.004),
                 (.026,-.006),(.032,-.006),(.034,-.004)],dark)
        aperture((0,.137,.25),[(.032,-.005),(.031,-.005),(.031,-.0065),(.032,-.0065)],steel)
        block((0,.106,.25),(.03,.017,.024),dark,.003)
        for s in [-1,1]:
            block((s*.037,.126,.25),(.022,.006,.012),dark,.001)
    pipe((0,.078,.532),(0,.121,.532),.011,dark,10)
    block((0,.132,.532),(.008,.025,.014),steel,.002)
    block((0,.146,.529),(.007,.005,.01),blue if heavy else hot,.001)
    for s in [-1,1]:
        block((s*.027,.121,.532),(.007,.044,.022),dark,.002,-s*.246)
    block((0,.103,.188),(.069,.014,.009),black,.002)
    for i in range(7):
        block(((i-3)*.008,.109,.182),(.0011,.005+(i%3==0)*.003,.002),alloy,0)

def gauge():
    global group,part
    group="Chamber regulator"
    p=V((-.126,.093,.316))
    n=V((-.23,.509,-.843)).normalized()
    u=V((1,0,0))
    u=(u-n*n.dot(u)).normalized()
    v=u.cross(n)
    pipe(p-n*.047,p,.041,steel,24)
    pipe(p-n*.009,p+n*.004,.043,copper,40)
    pipe(p+n*.001,p+n*.0048,.037,alloy,40)
    pipe(p+n*.002,p+n*.005,.035,black,40)
    # Needle angle = 1.11 - (-2.19 + 3.03 * pressure). The warning
    # and ready sectors sit at the physical limits of the sweep.
    for i in range(21):
        a=.27+i*3.03/20
        dir=u*cos(a)+v*sin(a)
        paintmark=blue if i<5 else fire if i>17 else alloy
        pipe(p+dir*.03+n*.006,p+dir*(.0215 if i%5==0 else .026)+n*.006,
             .00135 if i%5==0 else .00088,paintmark,6,False)
    for i in range(3):
        length=.014-.003*i
        center=p-v*(.016+.003*i)+n*.0059
        pipe(center-u*length,center+u*length,.00072,steel,5,False)
    group="Gauge needle"
    part=17
    center=p+n*.008
    axis=u*cos(1.11)+v*sin(1.11)
    tube([center-axis*.012,center-axis*.008,center+axis*.006,center+axis*.027],
         [.0023,.003,.0019,.00041],hot,8)
    group="Regulator hub"
    part=0
    pipe(p+n*.005,p+n*.011,.0054,steel,12)
    pipe(p+n*.01,p+n*.0116,.0023,black,8)
    for j in range(6):
        a=tau*j/6
        point=p+(.039*cos(a))*u+(.039*sin(a))*v
        pipe(point+n*.003,point+n*.005,.0024,steel,8,False)
        pipe(point+n*.004,point+n*.0055,.0013,black,6,False)

def gun(heavy):
    global group,part
    part=0
    name="Breaker" if heavy else "Mill"
    begin(name)
    accent=copper if heavy else paint
    light=blue if heavy else hot
    group="Receiver"
    # Bevelled receiver, dark elastomer end plate and exposed upper spine.
    block((0,-.019,.302),(.162,.166,.453),dark,.015)
    block((0,.036,.283),(.147,.073,.397),patina if heavy else steel,.012)
    block((0,.006,.136),(.172,.143,.097),rubber,.014)
    block((0,.014,.112),(.13,.108,.032),steel,.008)
    # A rear grip and magazine well leave clearance behind the support hand.
    block((0,-.157,.179),(.069,.165,.088),rubber,.01,.208,"X")
    block((0,-.251,.16),(.079,.026,.097),dark,.006,.208,"X")
    block((0,-.136,.343),(.123,.101,.142),steel,.009)
    block((0,-.19,.343),(.126,.023,.15),dark,.003)
    for j in range(6):
        block((0,-.112-j*.021,.187-j*.0044),(.073,.008,.087),dark,.001,.208,"X")
    for i in range(6):
        block((0,.038-i*.012,.094),(.089,.006,.008),rubber,.001)
    boxplate([(-.073,.143),(-.047,.096),(.047,.096),(.073,.143),(.073,.264),
              (.052,.295),(-.052,.295),(-.073,.264)],.083,.021,dark,.004)
    boxplate([(-.061,.158),(-.038,.108),(.038,.108),(.061,.158),(.061,.229),
              (-.061,.229)],.09,.012,steel)
    boxplate([(-.037,.156),(-.022,.111),(.022,.111),(.037,.156),(.037,.181),
              (-.037,.181)],.093,.008,rubber)
    for i in range(4):
        block((0,.095,.134+i*.012),(.05+i*.004,.005,.006),dark,.001)
    for s in [-1,1]:
        block((s*.057,.086,.161),(.009,.013,.049),accent,.001)
        hexbolt((s*.047,.092,.161),(0,1,0),.005)
        # Side plates and alternating slots reveal a recessed expansion joint.
        block((s*.076,.023,.336),(.018,.064,.336),dark,.005)
        block((s*.078,.053,.401),(.021,.049,.183),accent,.005)
        block((s*.088,.026,.407),(.012,.031,.173),steel,.003)
        for i in range(6):
            z=.351+i*.022
            block((s*.094,.036,z),(.006,.026,.009),black,.001,-.41,"X")
            block((s*.081,.078,z),(.017,.005,.012),dark,.001)
        for z in [.144,.219,.263,.321,.473]:
            hexbolt((s*.092,.021,z),(s,0,0),.007)
        block((s*.058,.075,.395),(.016,.035,.19),steel,.003)
        block((s*.055,.092,.403),(.014,.006,.137),rubber,.001)
        for j in range(4):
            block((s*.055,.096,.35+j*.012),(.012,.002,.005),light,.0004)
        edge((s*.074,.077,.327),(0,1,0),(0,0,1),.124,.0012,12)
        edge((s*.091,.052,.32),(s,0,0),(0,0,1),.129,.0009,8)
        edge((s*.047,.089,.129),(0,1,0),(0,0,1),.074,.0008,6)
    group="Sight rail"
    block((0,.075,.385),(.071,.027,.221),black,.005)
    for i in range(11):
        z=.287+i*.018
        block((0,.091,z),(.079,.012,.01),dark,.0016)
        block((0,.096,z),(.035,.005,.01),steel,.001)
    sight(heavy)
    handle(heavy)
    group="Breech"
    pipe((0,0,.467),(0,0,.574),.111,dark,24)
    pipe((0,0,.48),(0,0,.504),.113,steel,26)
    pipe((0,0,.512),(0,0,.531),.113,accent,28)
    for i in range(16):
        a=tau*i/16
        block((.113*cos(a),.113*sin(a),.534),(.012,.018,.062),dark,.002,a)
        pipe((.102*cos(a),.102*sin(a),.464),(.102*cos(a),.102*sin(a),.48),.007,alloy,7,False)
    if heavy:
        twin()
        gauge()
        for i in range(2):
            z=.286+i*.065
            block((-.081,.03,z),(.06,.046,.054),steel,.007)
            block((-.119,.029,z),(.023,.026,.044),dark,.004)
            hexbolt((-.131,.029,z),(-1,0,0),.007,copper)
        # Return line runs under the regulator to the receiver bulkhead.
        tube_arc((-.091,.026,.177),(-.145,.021,.178),(-.163,-.013,.253),
                 (-.118,.028,.275),.0085,dark,10)
        pipe((-.083,.025,.177),(-.105,.025,.178),.013,copper,8,False)
        pipe((-.103,.025,.178),(-.112,.023,.18),.011,steel,12)
        block((-.085,-.021,.302),(.013,.029,.16),patina,.002)
        for i in range(6):
            block((-.092,-.021,.245+i*.021),(.003,.023,.01),rubber,.0008,-.4,"X")
        tube_arc((-.125,.106,.338),(-.162,.139,.422),(-.184,.054,.515),
                 (-.114,.002,.617),.012,dark,12)
        tube_arc((-.126,.039,.327),(-.184,.012,.432),(-.157,.081,.486),
                 (-.107,.018,.574),.008,copper,10)
    else:
        drum()
        feed()
    glove(heavy)
    save(name,-1.7 if heavy else -3.2)

def import_cast():
    """Add the same animated GLBs the engine reads, facing the front view."""
    units = (("HornedStalker", 2.268, .50, .008), ("HoodedReaper", 2.595, .50, .1167),
             ("RamJuggernaut", 2.697, .4205465, .008), ("FurnaceKnight", 2.5644, .50, .008))
    for index, (name, scale, center, lift) in enumerate(units):
        old = set(bpy.data.objects)
        result = bpy.ops.import_scene.gltf(filepath=str(root / "Assets" / (name + ".glb")),
                                           import_pack_images=True)
        if 'FINISHED' not in result:
            raise RuntimeError("Cannot load " + name)
        imported = set(bpy.data.objects) - old
        # A parent keeps the bind pose and all imported actions intact.
        parent = bpy.data.objects.new(name + " display", None)
        bpy.context.scene.collection.objects.link(parent)
        parent.location = (index * 3.35, 0, scale * center + lift)
        parent.rotation_euler.z = -pi / 2
        parent.scale = (scale, scale, scale)
        for obj in imported:
            if obj.parent is None:
                obj.parent = parent
            if obj.type == "ARMATURE":
                obj.show_in_front = False
                obj.data.display_type = "STICK"
        print(name, "imported", flush=True)

if __name__=="__main__":
    gun(False)
    gun(True)
    if not preview:
        import_cast()
        # Clear machine-local paths from the saved Blender window layout.
        for screen in bpy.data.screens:
            for area in screen.areas:
                for space in area.spaces:
                    if space.type == 'FILE_BROWSER' and space.params:
                        # Blender serializes the whole directory buffer, including bytes after the NUL.
                        space.params.directory = b'/' * max(2, len(space.params.directory))
                        space.params.directory = b'//'
        bpy.ops.wm.save_as_mainfile(filepath=str(root/"Tools"/"IronChoir.blend"), compress=True)

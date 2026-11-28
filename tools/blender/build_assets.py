"""
CircuitVerse asset kit builder for Blender (4.x / 5.x).

Builds every original 3D asset procedurally, so the kit is reproducible and editable:
    blender --background --python tools/blender/build_assets.py

Outputs
    assets/blender/circuitverse_kit.blend   editable source scene (one collection per asset)
    assets/blender/export/circuitverse_kit.glb  all assets, one named mesh object each (Roblox import)
    assets/blender/export/asset_stats.json  triangle counts / sizes used for import verification

Units: authored in Roblox studs and converted with S = 0.28 m per stud, so the imported kit
lands at in-game scale (see ASSET_CATALOG.md for each asset's footprint).
"""
import bpy, bmesh, json, math, os, sys
from mathutils import Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(ROOT, "assets", "blender")
EXP_DIR = os.path.join(OUT_DIR, "export")
os.makedirs(EXP_DIR, exist_ok=True)
S = 0.28  # metres per stud

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"

# ----------------------------------------------------------------------- materials
MATS = {}
def mat(name, rgb, metal=0.0, rough=0.5, emit=None):
    if name in MATS:
        return MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    lin = [c ** 2.2 for c in rgb]
    bsdf.inputs["Base Color"].default_value = (*lin, 1)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    if emit:
        for key in ("Emission Color", "Emission"):
            if key in bsdf.inputs:
                bsdf.inputs[key].default_value = (*[c ** 2.2 for c in emit], 1)
                break
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = 2.0
    MATS[name] = m
    return m

PLASTIC_DARK = lambda: mat("CV_PlasticDark", (0.12, 0.12, 0.14), 0, 0.55)
METAL = lambda: mat("CV_Metal", (0.78, 0.78, 0.80), 1.0, 0.3)
COPPER = lambda: mat("CV_Copper", (0.85, 0.62, 0.35), 1.0, 0.35)

# ----------------------------------------------------------------------- primitive helpers
def _finish(obj, material):
    if material:
        obj.data.materials.append(material)
    return obj

def box(name, size, loc, material=None, bevel=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=[c * S for c in loc])
    o = bpy.context.active_object
    o.name = name
    o.scale = [c * S for c in size]
    bpy.ops.object.transform_apply(scale=True)
    if bevel > 0:
        mod = o.modifiers.new("bevel", "BEVEL")
        mod.width = bevel * S
        mod.segments = 2
        mod.limit_method = "ANGLE"
    return _finish(o, material)

def cyl(name, r, depth, loc, material=None, verts=16, axis="Z"):
    rot = {"Z": (0, 0, 0), "X": (0, math.pi / 2, 0), "Y": (math.pi / 2, 0, 0)}[axis]
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r * S, depth=depth * S, location=[c * S for c in loc], rotation=rot)
    o = bpy.context.active_object
    o.name = name
    return _finish(o, material)

def sphere(name, r, loc, material=None, seg=12, ring=8):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=seg, ring_count=ring, radius=r * S, location=[c * S for c in loc])
    o = bpy.context.active_object
    o.name = name
    return _finish(o, material)

def join(name, parts, collection):
    """Apply modifiers, join parts into one mesh object, set origin to bottom centre."""
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
        bpy.context.view_layer.objects.active = p
        for m in list(p.modifiers):
            bpy.ops.object.modifier_apply(modifier=m.name)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    o = bpy.context.active_object
    o.name = name
    o.data.name = name + "_mesh"
    # merge by distance + recalc normals keeps topology clean
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.00005)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(o.data)
    bm.free()
    # origin at bottom centre of the bounds
    xs = [v.co.x for v in o.data.vertices]; ys = [v.co.y for v in o.data.vertices]; zs = [v.co.z for v in o.data.vertices]
    pivot = Vector(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, min(zs)))
    for v in o.data.vertices:
        v.co -= pivot
    o.location = (0, 0, 0)
    for c in o.users_collection:
        c.objects.unlink(o)
    collection.objects.link(o)
    return o

ASSETS = []
def asset(name):
    def deco(fn):
        ASSETS.append((name, fn))
        return fn
    return deco

# ----------------------------------------------------------------------- components (board scale)
@asset("Resistor")
def _():
    body = cyl("b", 0.08, 0.6, (0, 0, 0.18), mat("CV_ResistorBody", (0.84, 0.75, 0.55), 0, 0.6), 16, "X")
    caps = [cyl("e%d" % i, 0.095, 0.08, (x, 0, 0.18), mat("CV_ResistorBody", (0.84, 0.75, 0.55)), 16, "X") for i, x in enumerate((-0.27, 0.27))]
    bands = [cyl("band%d" % i, 0.085, 0.04, (x, 0, 0.18), mat(n, c, 0, 0.5), 16, "X") for i, (x, n, c) in
             enumerate(((-0.15, "CV_BandRed", (0.8, 0.1, 0.1)), (-0.06, "CV_BandRed", (0.8, 0.1, 0.1)), (0.03, "CV_BandBrown", (0.45, 0.25, 0.1)), (0.18, "CV_BandGold", (0.85, 0.68, 0.2))))]
    leads = [cyl("l%d" % i, 0.014, 0.75, (x, 0, 0.18), METAL(), 6, "X") for i, x in enumerate((-0.68, 0.68))]
    legs = [cyl("g%d" % i, 0.014, 0.2, (x, 0, 0.08), METAL(), 6) for i, x in enumerate((-1.05, 1.05))]
    return [body] + caps + bands + leads + legs

@asset("LED")
def _():
    glass = mat("CV_LEDGlass", (0.95, 0.2, 0.2), 0, 0.1)
    return [cyl("rim", 0.13, 0.04, (0, 0, 0.22), glass, 20), cyl("body", 0.11, 0.22, (0, 0, 0.35), glass, 20),
            sphere("dome", 0.11, (0, 0, 0.46), glass, 20, 10),
            cyl("la", 0.012, 0.25, (-0.06, 0, 0.1), METAL(), 6), cyl("lk", 0.012, 0.22, (0.06, 0, 0.11), METAL(), 6)]

@asset("CapacitorElectrolytic")
def _():
    can = mat("CV_CapCan", (0.12, 0.22, 0.55), 0.2, 0.4)
    return [cyl("can", 0.15, 0.45, (0, 0, 0.32), can, 20), cyl("top", 0.14, 0.02, (0, 0, 0.555), METAL(), 20),
            box("stripe", (0.04, 0.02, 0.4), (0, -0.148, 0.32), mat("CV_CapStripe", (0.85, 0.85, 0.9))),
            cyl("l1", 0.012, 0.12, (-0.06, 0, 0.05), METAL(), 6), cyl("l2", 0.012, 0.12, (0.06, 0, 0.05), METAL(), 6)]

@asset("ChipDIP14")
def _():
    parts = [box("body", (1.7, 0.55, 0.14), (0, 0, 0.17), PLASTIC_DARK(), 0.01),
             cyl("notch", 0.06, 0.03, (-0.78, 0, 0.24), mat("CV_PlasticMid", (0.25, 0.25, 0.28)), 12)]
    for i in range(7):
        x = -0.75 + i * 0.25
        for y in (-0.31, 0.31):
            parts.append(box("pin", (0.06, 0.08, 0.2), (x, y, 0.1), METAL()))
    return parts

@asset("TactileButton")
def _():
    return [box("base", (0.5, 0.5, 0.16), (0, 0, 0.12), PLASTIC_DARK(), 0.01),
            box("plate", (0.46, 0.46, 0.02), (0, 0, 0.21), METAL()),
            cyl("cap", 0.13, 0.12, (0, 0, 0.27), mat("CV_ButtonCap", (0.85, 0.2, 0.2), 0, 0.4), 16)]

@asset("Breadboard")
def _():
    white = mat("CV_Breadboard", (0.95, 0.94, 0.9), 0, 0.7)
    parts = [box("board", (8, 6.2, 0.3), (0, 0, 0.15), white, 0.03),
             box("channel", (7.8, 0.18, 0.1), (0, 0, 0.31), mat("CV_BreadboardGroove", (0.8, 0.79, 0.75), 0, 0.8))]
    for y, n, c in ((2.52, "CV_RailRed", (0.86, 0.15, 0.15)), (2.92, "CV_RailBlue", (0.15, 0.39, 0.92)),
                    (-2.52, "CV_RailRed", (0.86, 0.15, 0.15)), (-2.92, "CV_RailBlue", (0.15, 0.39, 0.92))):
        parts.append(box("rail", (7.6, 0.04, 0.01), (0, y, 0.305), mat(n, c)))
    return parts

# ----------------------------------------------------------------------- boards
def devboard(name, w, d, pcbColor, chipSize, headerCount):
    pcb = mat("CV_PCB_" + name, pcbColor, 0.1, 0.5)
    parts = [box("pcb", (w, d, 0.1), (0, 0, 0.05), pcb, 0.04),
             box("chip", (chipSize, chipSize, 0.1), (0, 0, 0.15), PLASTIC_DARK(), 0.01),
             box("header", (w * 0.85, 0.22, 0.28), (0, d / 2 - 0.2, 0.24), PLASTIC_DARK()),
             box("usb", (0.5, 0.6, 0.35), (-w / 2 + 0.25, -0.2, 0.27), METAL(), 0.02)]
    for i in range(headerCount):
        x = -w * 0.4 + i * (w * 0.8 / max(1, headerCount - 1))
        parts.append(box("hp", (0.05, 0.05, 0.2), (x, d / 2 - 0.2, 0.45), mat("CV_Gold", (0.9, 0.72, 0.3), 1, 0.3)))
    parts.append(box("led", (0.1, 0.06, 0.05), (w / 2 - 0.4, -d / 2 + 0.25, 0.12), mat("CV_SMDLed", (0.9, 0.6, 0.1), 0, 0.3, emit=(0.9, 0.6, 0.1))))
    return parts

@asset("VoltaUno")
def _():
    return devboard("Uno", 2.6, 1.9, (0.0, 0.47, 0.55), 0.6, 14)

@asset("VoltaPi")
def _():
    p = devboard("Pi", 3.0, 2.0, (0.12, 0.5, 0.25), 0.55, 20)
    p.append(box("eth", (0.6, 0.55, 0.45), (1.25, -0.4, 0.32), METAL(), 0.02))
    return p

@asset("VoltaFPGA")
def _():
    p = devboard("FPGA", 3.2, 2.4, (0.43, 0.16, 0.63), 0.8, 16)
    for i in range(8):
        p.append(box("sw", (0.12, 0.2, 0.1), (-1.1 + i * 0.3, -0.9, 0.15), mat("CV_PlasticLight", (0.9, 0.9, 0.92))))
    p.append(box("seg", (0.7, 0.4, 0.06), (0.9, 0.2, 0.13), PLASTIC_DARK()))
    return p

# ----------------------------------------------------------------------- tools & instruments (bench scale)
@asset("SolderingIron")
def _():
    grip = mat("CV_IronGrip", (0.15, 0.4, 0.55), 0, 0.6)
    return [cyl("grip", 0.12, 1.1, (0, 0, 0), grip, 16, "X"), cyl("collar", 0.09, 0.35, (-0.72, 0, 0), METAL(), 16, "X"),
            cyl("tip", 0.035, 0.45, (-1.1, 0, 0), mat("CV_IronTip", (0.55, 0.55, 0.57), 1, 0.25), 10, "X"),
            cyl("cable", 0.03, 0.6, (0.85, 0, 0), PLASTIC_DARK(), 8, "X")]

@asset("SolderStation")
def _():
    body = mat("CV_StationBody", (0.16, 0.17, 0.2), 0.2, 0.5)
    return [box("body", (2.0, 1.8, 1.2), (0, 0, 0.6), body, 0.06),
            box("screen", (1.2, 0.05, 0.5), (0, -0.91, 0.75), mat("CV_ScreenOrange", (0.95, 0.5, 0.15), 0, 0.2, emit=(0.95, 0.5, 0.15))),
            cyl("knob", 0.16, 0.15, (0.6, -0.95, 0.35), METAL(), 16, "Y"),
            cyl("holder", 0.15, 0.9, (1.4, 0, 0.45), METAL(), 12),
            box("sponge", (0.8, 0.6, 0.18), (-1.5, 0.2, 0.09), mat("CV_Sponge", (0.92, 0.78, 0.25), 0, 0.95))]

@asset("Multimeter")
def _():
    shell = mat("CV_MeterShell", (0.98, 0.74, 0.16), 0, 0.5)
    return [box("shell", (1.0, 0.35, 1.7), (0, 0, 0.85), shell, 0.06),
            box("face", (0.82, 0.05, 1.45), (0, -0.18, 0.85), PLASTIC_DARK()),
            box("lcd", (0.65, 0.04, 0.35), (0, -0.21, 1.35), mat("CV_LCD", (0.66, 0.74, 0.6), 0, 0.3)),
            cyl("dial", 0.22, 0.08, (0, -0.22, 0.78), mat("CV_PlasticMid", (0.25, 0.25, 0.28)), 20, "Y"),
            cyl("jackR", 0.05, 0.06, (-0.2, -0.22, 0.25), mat("CV_JackRed", (0.85, 0.1, 0.1)), 10, "Y"),
            cyl("jackB", 0.05, 0.06, (0.2, -0.22, 0.25), PLASTIC_DARK(), 10, "Y")]

@asset("Oscilloscope")
def _():
    body = mat("CV_ScopeBody", (0.24, 0.26, 0.31), 0.1, 0.5)
    parts = [box("body", (2.6, 1.6, 1.8), (0, 0, 0.9), body, 0.08),
             box("bezel", (1.6, 0.05, 1.15), (-0.4, -0.81, 1.0), PLASTIC_DARK()),
             box("screen", (1.4, 0.03, 0.95), (-0.4, -0.84, 1.0), mat("CV_ScopeScreen", (0.03, 0.09, 0.07), 0, 0.15, emit=(0.02, 0.12, 0.08)))]
    for i in range(6):
        parts.append(cyl("knob", 0.09, 0.1, (0.75 + (i % 2) * 0.3, -0.85, 0.5 + (i // 2) * 0.35), METAL(), 12, "Y"))
    for x in (-1.0, 0.2):
        parts.append(cyl("probe", 0.06, 0.05, (x, -0.85, 0.25), mat("CV_Gold", (0.9, 0.72, 0.3), 1, 0.3), 10, "Y"))
    return parts

@asset("PowerSupply")
def _():
    body = mat("CV_PSUBody", (0.18, 0.2, 0.25), 0.1, 0.5)
    return [box("body", (2.2, 1.8, 1.4), (0, 0, 0.7), body, 0.06),
            box("display", (1.4, 0.04, 0.5), (-0.2, -0.91, 0.95), mat("CV_ScreenGreen", (0.2, 0.85, 0.55), 0, 0.2, emit=(0.2, 0.85, 0.55))),
            cyl("kV", 0.12, 0.1, (0.75, -0.95, 0.95), METAL(), 14, "Y"), cyl("kI", 0.12, 0.1, (0.75, -0.95, 0.55), METAL(), 14, "Y"),
            cyl("post+", 0.07, 0.15, (-0.5, -0.95, 0.35), mat("CV_JackRed", (0.85, 0.1, 0.1)), 10, "Y"),
            cyl("post-", 0.07, 0.15, (-0.15, -0.95, 0.35), PLASTIC_DARK(), 10, "Y")]

@asset("LabStool")
def _():
    seat = mat("CV_StoolSeat", (0.35, 0.2, 0.55), 0, 0.7)
    parts = [cyl("seat", 0.9, 0.3, (0, 0, 2.6), seat, 24), cyl("post", 0.12, 2.0, (0, 0, 1.45), METAL(), 12),
             cyl("ring", 0.65, 0.08, (0, 0, 1.0), METAL(), 24)]
    for i in range(5):
        a = i * 2 * math.pi / 5
        leg = box("leg", (1.1, 0.16, 0.12), (math.cos(a) * 0.55, math.sin(a) * 0.55, 0.3), METAL())
        leg.rotation_euler = (0, 0, a)
        parts.append(leg)
    return parts

@asset("CircuitVerseLogo")
def _():
    bpy.ops.object.text_add(location=(0, 0, 0))
    t = bpy.context.active_object
    t.data.body = "CircuitVerse"
    t.data.extrude = 0.08
    t.data.bevel_depth = 0.0
    t.data.resolution_u = 3
    t.data.align_x = "CENTER"
    t.scale = (S * 1.6, S * 1.6, S * 1.6)
    t.rotation_euler = (math.pi / 2, 0, 0)
    bpy.ops.object.convert(target="MESH")
    t.data.materials.append(mat("CV_LogoPurple", (0.55, 0.36, 0.96), 0.2, 0.35))
    bpy.context.view_layer.update()
    half = t.dimensions.x / 2 / S  # text half-width in studs, so the bar sits just left of the wordmark
    bolt = box("bolt", (0.25, 0.12, 1.2), (-half - 0.45, 0, 0.6), mat("CV_LogoCyan", (0.13, 0.83, 0.93), 0.2, 0.3, emit=(0.13, 0.83, 0.93)))
    bolt.rotation_euler = (0, math.radians(20), 0)
    return [t, bolt]

# ----------------------------------------------------------------------- build
stats = {}
x_cursor = 0.0
for name, fn in ASSETS:
    coll = bpy.data.collections.new(name)
    scene.collection.children.link(coll)
    parts = fn()
    obj = join(name, parts, coll)
    xs = [v.co.x for v in obj.data.vertices]; ys = [v.co.y for v in obj.data.vertices]; zs = [v.co.z for v in obj.data.vertices]
    size = (max(xs) - min(xs), max(ys) - min(ys), max(zs) - min(zs))
    obj.location = (x_cursor + size[0] / 2, 0, 0)
    x_cursor += size[0] + 0.3
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    stats[name] = {"triangles": tris, "size_m": [round(s, 4) for s in size], "size_studs": [round(s / S, 2) for s in size],
                   "materials": [m.name for m in obj.data.materials]}

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT_DIR, "circuitverse_kit.blend"))
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=os.path.join(EXP_DIR, "circuitverse_kit.glb"), export_format="GLB", use_selection=True,
                          export_apply=True, export_yup=True, export_cameras=False, export_lights=False)
with open(os.path.join(EXP_DIR, "asset_stats.json"), "w") as f:
    json.dump(stats, f, indent=2)
print("CircuitVerse_ASSETS_OK", json.dumps({k: v["triangles"] for k, v in stats.items()}))

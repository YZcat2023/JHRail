"""
Build the JHRail 2000s East-Asian pedestrian library.

Runs inside Blender 4.2 with MPFB2 installed in the user extension repo
(BLENDER_USER_EXTENSIONS etc.). Reads tools/pedestrians/pedestrian_library.json
and the graded textures produced by prep_textures.py, creates each MakeHuman hm08
character via MPFB2, bakes a relaxed arms-down rest stance, adds period-appropriate
headgear / woven bags / duffels / suitcases / backpacks / shoulder pole, decimates,
joins to one skinned mesh and exports GLB + catalog.json to assets/models/pedestrians.

Usage (PowerShell):
  $env:MPFB_ASSETS = "$env:TEMP\jhrail_ped_src\mh_repo\base"
  $env:BLENDER_USER_CONFIG = "$env:TEMP\jhrail_ped_src\bl_cfg"
  $env:BLENDER_USER_SCRIPTS = "$env:TEMP\jhrail_ped_src\bl_scripts"
  $env:BLENDER_USER_EXTENSIONS = "$env:TEMP\jhrail_ped_src\bl_ext"
  & "C:\...\blender-4.2.0-windows-x64\blender.exe" --background --python tools/pedestrians/build_pedestrians.py
"""
import bpy
import addon_utils
import importlib
import json
import math
import os
import subprocess
import sys
import tempfile
import time
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
LIB_PATH = os.path.join(HERE, "pedestrian_library.json")
TEX_MANIFEST_PATH = os.path.join(ROOT, "build", "pedestrians", "tex", "manifest.json")
OUT_DIR = os.path.join(ROOT, "assets", "models", "pedestrians")
ASSETS = os.environ.get("MPFB_ASSETS", os.path.join(tempfile.gettempdir(), "jhrail_ped_src", "mh_repo", "base"))
os.makedirs(OUT_DIR, exist_ok=True)

LIB = json.load(open(LIB_PATH, "r", encoding="utf-8"))
TEX = json.load(open(TEX_MANIFEST_PATH, "r", encoding="utf-8"))

# ---- MPFB boot
addon_utils.enable("bl_ext.user_default.mpfb", default_set=True, persistent=True)
_ad = bpy.context.preferences.addons["bl_ext.user_default.mpfb"]
_ad.preferences.mpfb_second_root = ASSETS
_mod = lambda name: importlib.import_module("bl_ext.user_default.mpfb.services." + name)
LocationService = _mod("locationservice").LocationService
LocationService.update_second_root()
HumanService = _mod("humanservice").HumanService
TargetService = _mod("targetservice").TargetService
AssetService = _mod("assetservice").AssetService

MAT_CACHE = {}
IMG_CACHE = {}
ACCESSORY_TRIS = 0

def deselect_all():
    for o in list(bpy.context.selected_objects):
        o.select_set(False)

def activate(o):
    deselect_all()
    o.select_set(True)
    bpy.context.view_layer.objects.active = o

def clear_scene():
    if bpy.context.object and bpy.context.object.mode != 'OBJECT':
        bpy.ops.object.mode_set(mode='OBJECT')
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.images, bpy.data.armatures,
                 bpy.data.actions, bpy.data.cameras, bpy.data.lights, bpy.data.node_groups, bpy.data.worlds):
        for b in list(coll):
            if b.users == 0:
                try: coll.remove(b)
                except Exception: pass
    MAT_CACHE.clear()
    IMG_CACHE.clear()

def load_image(path):
    key = os.path.normcase(os.path.abspath(path))
    if key not in IMG_CACHE:
        IMG_CACHE[key] = bpy.data.images.load(path, check_existing=False)
    return IMG_CACHE[key]

def close_asset_material(mat, tex_path):
    """Replace MPFB diffuse/alpha textures with our graded downscale; drop normal maps."""
    if mat is None or not mat.use_nodes:
        return
    img = load_image(tex_path)
    nt = mat.node_tree
    for n in list(nt.nodes):
        if n.type == 'TEX_IMAGE':
            if n.name.startswith("DiffuseTexture") or n.name.startswith("AlphaMapTexture"):
                n.image = img
            else:
                nt.nodes.remove(n)
        elif n.type == 'NORMAL_MAP':
            nt.nodes.remove(n)
    bsdf = next((n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    if bsdf:
        nm = mat.name.lower()
        if "body" in nm:
            bsdf.inputs["Roughness"].default_value = 0.68
        elif "hair" in nm or "short" in nm or "bob" in nm or "ponytail" in nm or "braid" in nm or "long" in nm:
            bsdf.inputs["Roughness"].default_value = 0.82
        elif "shoes" in nm:
            bsdf.inputs["Roughness"].default_value = 0.62
        elif "low-poly" in nm:
            bsdf.inputs["Roughness"].default_value = 0.35
        else:
            bsdf.inputs["Roughness"].default_value = 0.86

def accessory_material(key):
    if key in MAT_CACHE:
        return MAT_CACHE[key]
    m = bpy.data.materials.new("PedMat_" + key)
    m.use_nodes = True
    bsdf = next((n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    tex_path = TEX["materials"].get(key)
    if tex_path and os.path.exists(tex_path):
        tex = m.node_tree.nodes.new("ShaderNodeTexImage")
        tex.image = load_image(tex_path)
        m.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    else:
        base = (LIB.get("materials", {}).get(key, {}) or {}).get("base", [0.5, 0.5, 0.5])
        bsdf.inputs["Base Color"].default_value = (base[0], base[1], base[2], 1.0)
    rough = 0.9
    metallic = 0.0
    if key == "suitcase_dark": rough = 0.58
    if key == "helmet_orange": rough = 0.34
    if key == "metal_dark": rough = 0.5; metallic = 0.65
    if key == "pole_wood": rough = 0.86
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metallic
    MAT_CACHE[key] = m
    return m

def assign_mat(o, key):
    o.data.materials.clear()
    o.data.materials.append(accessory_material(key))

def add_bevel(o, width, segments=1):
    if width <= 0:
        return
    activate(o)
    mod = o.modifiers.new("Bevel", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = 'ANGLE'
    mod.angle_limit = math.radians(35.0)
    bpy.ops.object.modifier_apply(modifier=mod.name)

def smooth_obj(o):
    for p in o.data.polygons:
        p.use_smooth = True

def make_box(name, size, loc, rot, mat_key, bevel=0.03, segments=1, smooth=False):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rot)
    o = bpy.context.object
    o.name = name
    o.scale = size
    activate(o)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    add_bevel(o, bevel, segments)
    if smooth: smooth_obj(o)
    assign_mat(o, mat_key)
    return o

def make_sphere(name, radii, loc, rot, mat_key, segments=14, rings=8):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=rings, radius=1.0, location=loc, rotation=rot)
    o = bpy.context.object
    o.name = name
    o.scale = radii
    activate(o)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    smooth_obj(o)
    assign_mat(o, mat_key)
    return o

def make_cyl(name, radius, depth, loc, rot, mat_key, verts=10, smooth=True):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=loc, rotation=rot)
    o = bpy.context.object
    o.name = name
    if smooth: smooth_obj(o)
    assign_mat(o, mat_key)
    return o

def make_torus(name, major, minor, loc, rot, mat_key, major_seg=12, minor_seg=5, scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor, major_segments=major_seg,
                                     minor_segments=minor_seg, location=loc, rotation=rot)
    o = bpy.context.object
    o.name = name
    o.scale = scale
    activate(o)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    smooth_obj(o)
    assign_mat(o, mat_key)
    return o

def bind_object(o, rig, bone):
    vg = o.vertex_groups.get(bone)
    if vg is None:
        vg = o.vertex_groups.new(name=bone)
    vg.add(list(range(len(o.data.vertices))), 1.0, 'REPLACE')
    mod = o.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    o.parent = rig
    o.matrix_parent_inverse = rig.matrix_world.inverted()
    return o

def bone_point(rig, bone, tail=False):
    b = rig.data.bones[bone]
    p = b.tail_local if tail else b.head_local
    return rig.matrix_world @ p

def add_woven_bag(parts, rig, loc, size, mat_key, rot=(0, 0, 0), bone="hand_r", handles=True, handle_mat="canvas_khaki"):
    w, d, h = size
    # main sack
    parts.append(bind_object(make_box("WovenSack", (w, d, h), loc, rot, mat_key, bevel=0.055, segments=2, smooth=True), rig, bone))
    # two arched handle loops on top (XZ plane, front/back offsets)
    if handles:
        for sy in (-0.09, 0.09):
            hp = (loc[0], loc[1] + sy, loc[2] + h * 0.5 + 0.055)
            parts.append(bind_object(make_torus("BagHandle", 0.13, 0.014, hp, (math.radians(90), 0, 0), handle_mat, scale=(1.0, 1.0, 0.9)), rig, bone))
        # dark top stitched seam band
        parts.append(bind_object(make_box("BagSeam", (w * 0.96, d * 1.02, 0.024), (loc[0], loc[1], loc[2] + h * 0.45), rot, "canvas_khaki", bevel=0.005), rig, bone))

def add_duffel(parts, rig, loc, mat_key, bone="hand_l", rot=(0, 0, 0)):
    w, d, h = 0.58, 0.30, 0.33
    parts.append(bind_object(make_box("DuffelBody", (w, d, h), loc, rot, mat_key, bevel=0.115, segments=2, smooth=True), rig, bone))
    for sy in (-0.075, 0.075):
        hp = (loc[0], loc[1] + sy, loc[2] + h * 0.5 + 0.045)
        parts.append(bind_object(make_torus("DuffelHandle", 0.125, 0.012, hp, (math.radians(90), 0, 0), "rope_cloth", scale=(1.05, 1.0, 0.85)), rig, bone))
    # zipper strip
    parts.append(bind_object(make_box("DuffelZip", (w * 0.82, 0.022, 0.018), (loc[0], loc[1] - 0.05, loc[2] + h * 0.5 - 0.005), rot, "metal_dark", bevel=0.004), rig, bone))

def add_suitcase(parts, rig, hand, side, bone="hand_r"):
    # body stands on the ground; telescoping handle reaches the hand
    cx = hand.x + side * 0.13
    cy = hand.y + 0.14
    body_h = 0.44
    body_w, body_d = 0.38, 0.24
    cz = 0.035 + body_h * 0.5
    parts.append(bind_object(make_box("SuitcaseShell", (body_w, body_h, body_d), (cx, cy, cz), (0, 0, 0), "suitcase_dark", bevel=0.045, segments=2, smooth=True), rig, bone))
    # front rib details
    for k in (-1, 0, 1):
        parts.append(bind_object(make_box("SuitcaseRib", (0.018, body_h * 0.78, 0.018), (cx + k * 0.10, cy - body_d * 0.5 - 0.004, cz), (0, 0, 0), "suitcase_dark", bevel=0.006), rig, bone))
    # wheels
    for sx in (-0.13, 0.13):
        for sy in (-0.075, 0.075):
            parts.append(bind_object(make_cyl("SuitcaseWheel", 0.035, 0.04, (cx + sx, cy + sy, 0.035), (math.radians(90), 0, 0), "metal_dark", verts=10), rig, bone))
    # two rods + top crossbar up to the hand
    top_z = cz + body_h * 0.5
    rod_bottom = top_z - 0.015
    rod_top = hand.z - 0.015
    rod_len = max(0.18, rod_top - rod_bottom)
    rod_cz = (rod_bottom + rod_top) * 0.5
    for sx in (-0.09, 0.09):
        parts.append(bind_object(make_cyl("SuitcaseRod", 0.012, rod_len, (cx + sx, cy + 0.03, rod_cz), (0, 0, 0), "metal_dark", verts=8), rig, bone))
    parts.append(bind_object(make_cyl("SuitcaseGrip", 0.022, 0.24, (cx, cy + 0.03, rod_top), (0, math.radians(90), 0), "metal_dark", verts=8), rig, bone))

def add_backpack(parts, rig, loc, mat_key, bone="spine_03", rot=(0, 0, 0)):
    w, d, h = 0.36, 0.20, 0.46
    parts.append(bind_object(make_box("BackpackBody", (w, d, h), loc, rot, mat_key, bevel=0.065, segments=2, smooth=True), rig, bone))
    parts.append(bind_object(make_box("BackpackPocket", (w * 0.68, 0.07, h * 0.42), (loc[0], loc[1] + d * 0.5 + 0.025, loc[2] - h * 0.14), rot, mat_key, bevel=0.03, segments=1, smooth=True), rig, bone))
    # shoulder strap loops
    for sx in (-0.115, 0.115):
        parts.append(bind_object(make_box("BackpackStrap", (0.045, 0.30, 0.028), (loc[0] + sx, loc[1] - 0.015, loc[2] + h * 0.52), (math.radians(8), 0, 0), "rope_cloth", bevel=0.01), rig, bone))

def add_shoulder_pole(parts, rig, shoulder_z, mat_a, mat_b):
    pole_len = 1.82
    pz = shoulder_z + 0.06
    parts.append(bind_object(make_cyl("ShoulderPole", 0.023, pole_len, (0, 0.06, pz), (0, math.radians(90), 0), "pole_wood", verts=10), rig, "spine_03"))
    for side, mat in ((-1.0, mat_a), (1.0, mat_b)):
        bx = side * 0.78
        bz = pz - 0.72
        # rope from pole down to each sack
        parts.append(bind_object(make_cyl("PoleRope", 0.009, 0.44, (bx, 0.025, pz - 0.25), (0, 0, 0), "rope_cloth", verts=6), rig, "spine_03"))
        add_woven_bag(parts, rig, (bx, 0.025, bz), (0.46, 0.30, 0.48), mat, rot=(0, 0, side * 0.06), bone="spine_03", handles=True)

def add_helmet(parts, rig, head_center, head_top, mat_key="helmet_orange"):
    parts.append(bind_object(make_sphere("HardHatDome", (0.132, 0.148, 0.10), (head_center.x, head_center.y - 0.005, head_top - 0.035), (0, 0, 0), mat_key, segments=14, rings=7), rig, "head"))
    parts.append(bind_object(make_cyl("HardHatBrim", 1.0, 0.02, (head_center.x, head_center.y - 0.025, head_top - 0.105), (0, 0, 0), mat_key, verts=16, smooth=True), rig, "head"))
    # scale the brim into an ellipse (created with radius 1.0 above -> scale after bind is wrong; rebuild via scale)
    brim = parts.pop()
    # detach vertex groups not needed; directly rescale mesh verts around its origin
    activate(brim)
    for v in brim.data.vertices:
        v.co.x *= 0.165
        v.co.y *= 0.182
    parts.append(brim)
    # ridge
    parts.append(bind_object(make_box("HardHatRidge", (0.035, 0.24, 0.025), (head_center.x, head_center.y - 0.005, head_top + 0.04), (math.radians(4), 0, 0), mat_key, bevel=0.01, segments=2, smooth=True), rig, "head"))

def add_cloth_cap(parts, rig, head_center, head_top, mat_key="cap_grey"):
    parts.append(bind_object(make_sphere("ClothCapDome", (0.122, 0.135, 0.07), (head_center.x, head_center.y, head_top - 0.035), (0, 0, 0), mat_key, segments=14, rings=7), rig, "head"))
    parts.append(bind_object(make_box("ClothCapBrim", (0.235, 0.16, 0.022), (head_center.x, head_center.y - 0.155, head_top - 0.085), (math.radians(-8), 0, 0), mat_key, bevel=0.025, segments=2, smooth=True), rig, "head"))

def add_headgear(parts, rig, key):
    head = rig.data.bones["head"]
    hc = rig.matrix_world @ ((head.head_local + head.tail_local) * 0.5)
    top = rig.matrix_world @ head.tail_local
    if key.startswith("helmet"):
        add_helmet(parts, rig, hc, top.z, "helmet_orange")
    elif key.startswith("cap"):
        add_cloth_cap(parts, rig, hc, top.z, "cap_grey")

def add_luggage(parts, rig, v):
    hand_l = bone_point(rig, "hand_l")
    hand_r = bone_point(rig, "hand_r")
    side_sign = {"l": -1.0, "r": 1.0}
    for item in v.get("luggage", []):
        t = item.get("type", "")
        anchor = item.get("anchor", "hand_r")
        mat = item.get("mat", "canvas_khaki")
        if t == "woven":
            if anchor == "back":
                add_woven_bag(parts, rig, (0.02, 0.29, 1.10), (0.62, 0.34, 0.52), mat, rot=(0.05, 0.10, 0.18), bone="spine_03", handles=True)
            else:
                side = -1.0 if anchor == "hand_l" else 1.0
                hp = hand_l if side < 0 else hand_r
                add_woven_bag(parts, rig, (hp.x + side * 0.045, hp.y + 0.02, hp.z - 0.37), (0.54, 0.34, 0.56), mat, rot=(0, 0, side * 0.05), bone=anchor, handles=True)
        elif t == "duffel":
            if anchor == "back":
                add_backpack(parts, rig, (0.0, 0.22, 1.18), mat, bone="spine_03")
            else:
                side = -1.0 if anchor == "hand_l" else 1.0
                hp = hand_l if side < 0 else hand_r
                add_duffel(parts, rig, (hp.x + side * 0.055, hp.y + 0.03, hp.z - 0.27), mat, bone=anchor, rot=(0, 0, side * 0.04))
        elif t == "suitcase":
            side = -1.0 if anchor == "hand_l" else 1.0
            hp = hand_l if side < 0 else hand_r
            add_suitcase(parts, rig, hp, side, bone=anchor)
        elif t == "backpack":
            add_backpack(parts, rig, (0.0, 0.20, 1.16), mat, bone="spine_03")
        elif t == "shoulder_pole":
            neck_z = bone_point(rig, "neck_01").z
            add_shoulder_pole(parts, rig, neck_z - 0.16, mat, item.get("mat_alt", mat))
    carry = str(v.get("carry", "none"))
    if carry in ("l", "r") and not v.get("luggage"):
        pass

def apply_mask_modifiers_physically(o):
    """Turn MPFB's MASK modifiers (helper hiding + body deletion under clothes) into real
    topology deletion, because glTF export does not evaluate non-armature modifiers."""
    masks = [m for m in o.modifiers if m.type == 'MASK']
    if not masks:
        return
    keep = [True] * len(o.data.vertices)
    for m in masks:
        g = o.vertex_groups.get(m.vertex_group)
        if g is None:
            continue
        for vv in o.data.vertices:
            w = 0.0
            for ge in vv.groups:
                if ge.group == g.index:
                    w = ge.weight
                    break
            inside = w > 0.5
            if m.invert_vertex_group:
                inside = not inside
            if not inside:
                keep[vv.index] = False
    removed = sum(1 for k in keep if not k)
    if removed > 0:
        activate(o)
        bpy.ops.object.mode_set(mode='EDIT')
        bpy.ops.mesh.select_mode(type='VERT')
        bpy.ops.mesh.select_all(action='DESELECT')
        bpy.ops.object.mode_set(mode='OBJECT')
        for vv in o.data.vertices:
            vv.select = not keep[vv.index]
        bpy.ops.object.mode_set(mode='EDIT')
        bpy.ops.mesh.delete(type='VERT')
        bpy.ops.object.mode_set(mode='OBJECT')
    for m in list(o.modifiers):
        if m.type == 'MASK':
            o.modifiers.remove(m)
    print("[ped] mask-delete %s: -%d verts -> %d" % (o.name, removed, len(o.data.vertices)), flush=True)


def bake_shape_mix(o):
    if not o.data.shape_keys:
        return
    for m in o.modifiers:
        if m.type != 'ARMATURE':
            m.show_viewport = False
            m.show_render = False
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    ev = o.evaluated_get(dg)
    new_me = bpy.data.meshes.new_from_object(ev, preserve_all_data_layers=True, depsgraph=dg)
    old_me = o.data
    if len(new_me.vertices) != len(old_me.vertices):
        raise RuntimeError("shape key bake changed topology for %s: %d -> %d" % (o.name, len(old_me.vertices), len(new_me.vertices)))
    if len(new_me.materials) == 0:
        for mat in old_me.materials:
            new_me.materials.append(mat)
    o.data = new_me
    if old_me.users == 0:
        bpy.data.meshes.remove(old_me)

def remove_non_armature_modifiers(o):
    # drop MPFB's (often disabled) subsurf/helper modifiers; keep the compact base meshes and the armature
    for m in list(o.modifiers):
        if m.type != 'ARMATURE':
            o.modifiers.remove(m)

def apply_rest_stance(rig, mesh_objs):
    # rotate arms from MakeHuman's A-pose down to a relaxed street stance
    rot_specs = [("upperarm_l", 'Y', 30.0), ("upperarm_r", 'Y', -30.0),
                 ("lowerarm_l", 'X', -10.0), ("lowerarm_r", 'X', -10.0)]
    for name, axis, deg in rot_specs:
        pb = rig.pose.bones.get(name)
        if pb is None:
            continue
        rest = rig.data.bones[name].matrix_local.to_3x3()
        R = Matrix.Rotation(math.radians(deg), 3, axis)
        local = rest.inverted() @ R @ rest
        pb.rotation_mode = 'QUATERNION'
        pb.rotation_quaternion = local.to_quaternion() @ pb.rotation_quaternion
    bpy.context.view_layer.update()
    # bake posed mesh data into each mesh, then make the pose the new rest pose, then re-add skinned modifier
    for o in mesh_objs:
        activate(o)
        arm = next((m for m in o.modifiers if m.type == 'ARMATURE'), None)
        if arm is not None:
            bpy.ops.object.modifier_apply(modifier=arm.name)
    activate(rig)
    bpy.ops.object.mode_set(mode='POSE')
    bpy.ops.pose.select_all(action='SELECT')
    bpy.ops.pose.armature_apply(selected=False)
    bpy.ops.object.mode_set(mode='OBJECT')
    for o in mesh_objs:
        mod = o.modifiers.new("Armature", "ARMATURE")
        mod.object = rig
        o.parent = rig
        o.matrix_parent_inverse = rig.matrix_world.inverted()

def decimate_mesh(o, target_tris):
    tris = sum(max(0, len(p.vertices) - 2) for p in o.data.polygons)
    if tris <= target_tris * 1.05:
        return tris
    ratio = max(0.05, float(target_tris) / float(max(1, tris)))
    activate(o)
    mod = o.modifiers.new("Decimate", "DECIMATE")
    mod.decimate_type = 'COLLAPSE'
    mod.ratio = ratio
    mod.use_collapse_triangulate = True
    # put decimate before armature so applied weights remain clean
    try:
        bpy.ops.object.modifier_move_to_index(modifier=mod.name, index=0)
    except Exception:
        pass
    bpy.ops.object.modifier_apply(modifier=mod.name)
    return sum(max(0, len(p.vertices) - 2) for p in o.data.polygons)

def tri_count(o):
    return sum(max(0, len(p.vertices) - 2) for p in o.data.polygons)

def build_variant(v, idx):
    global ACCESSORY_TRIS
    t0 = time.time()
    clear_scene()
    md = TargetService.get_default_macro_info_dict()
    md.update({
        "gender": float(v["gender"]), "age": float(v["age"]), "muscle": float(v["muscle"]),
        "weight": float(v["weight"]), "height": float(v["height"]), "proportions": float(v["proportions"]),
    })
    md["race"] = dict(v["race"])
    # 关键 1：保留 MakeHuman 的 helper/joint 辅助几何，但用 MASK("body") 标记，稍后在
    # 烘焙前物理删除它们（直接关掉 mask 会把裙状 helper-skirt 等暴露进成品）。
    # 关键 2：feet_on_ground=False 让网格和 game_engine 骨架处于同一坐标系；默认 True 只把
    # 网格抬高约 0.83m 而骨架不动，后续转臂、挂包、头盔都会绕错位置。导出前再整体抬到地面。
    body = HumanService.create_human(mask_helpers=True, detailed_helpers=False, feet_on_ground=False,
                                     macro_detail_dict=md)
    body.name = "Human"
    skin_path = os.path.join(ASSETS, "skins", v["skin"], v["skin"] + ".mhmat")
    HumanService.set_character_skin(skin_path, body, skin_type="GAMEENGINE")
    rig = HumanService.add_builtin_rig(body, "game_engine")
    rig.name = "Rig"

    assets = [
        ("eyes", "low-poly/low-poly.mhclo", "Eyes"),
        ("eyebrows", "eyebrow001/eyebrow001.mhclo", "Eyebrows"),
        ("hair", v["hair"] + "/" + v["hair"] + ".mhclo", "Hair"),
        ("clothes", v["clothes"] + "/" + v["clothes"] + ".mhclo", "Clothes"),
        ("clothes", v["shoes"] + "/" + v["shoes"] + ".mhclo", "Clothes"),
    ]
    added = {}
    for sub, frag, at in assets:
        p = AssetService.find_asset_absolute_path(frag, asset_subdir=sub)
        if p is None:
            raise RuntimeError("asset not found: %s %s" % (sub, frag))
        r = HumanService.add_mhclo_asset(p, body, asset_type=at, material_type="GAMEENGINE")
        added[at + ":" + frag.split("/")[0]] = r

    # map the created asset objects for grading / selection
    mesh_objs = [o for o in bpy.data.objects if o.type == 'MESH']
    clothes_obj = next((o for o in mesh_objs if v["clothes"] in o.name), None)
    shoes_obj = next((o for o in mesh_objs if v["shoes"] in o.name), None)
    hair_obj = next((o for o in mesh_objs if o.name.endswith("." + v["hair"])), None)
    eyebrow_obj = next((o for o in mesh_objs if "eyebrow" in o.name.lower()), None)
    eyes_obj = next((o for o in mesh_objs if "low-poly" in o.name.lower()), None)

    # replace textures + strip normal maps
    for mat in list(bpy.data.materials):
        if not mat.use_nodes:
            continue
        nm = mat.name
        if nm == "Human.body":
            close_asset_material(mat, TEX["variants"][v["id"]]["skin"])
        elif v["clothes"] in nm:
            close_asset_material(mat, TEX["variants"][v["id"]]["clothes"])
        elif v["shoes"] in nm:
            close_asset_material(mat, TEX["variants"][v["id"]]["shoes"])
        elif ("." + v["hair"]) in nm or nm.endswith(v["hair"]):
            close_asset_material(mat, TEX["variants"][v["id"]]["hair"])
        elif "eyebrow" in nm.lower() and "eyebrow" in TEX["variants"][v["id"]]:
            close_asset_material(mat, TEX["variants"][v["id"]]["eyebrow"])

    # MPFB stores macro/race targets as shape keys: bake the *current mix* into mesh data before clearing,
    # otherwise every variant snaps back to the neutral base mesh.  Disabled helper modifiers are skipped.
    for o in mesh_objs:
        apply_mask_modifiers_physically(o)
        bake_shape_mix(o)
        remove_non_armature_modifiers(o)

    apply_rest_stance(rig, mesh_objs)

    # decimate primary meshes
    # 身体/衣服必须保留足够拓扑：此前 2500/3400 的过强 collapse 会把腿崩成裙状、
    # 工装裤出现大面积破洞。这里保留约 18k tris/人，20 个近处行人也只有 ~360k tris。
    targets = {body.name: 6500, clothes_obj.name if clothes_obj else "": 8000,
               hair_obj.name if hair_obj else "": 1800, shoes_obj.name if shoes_obj else "": 1100}
    for o in mesh_objs:
        if o.name in targets:
            decimate_mesh(o, targets[o.name])

    # Shift the whole character (mesh + rig) so feet are on z=0 BEFORE accessories:
    # backpack heights, suitcase wheel z and ground clearance are all authored in ground coords.
    zmin_pre = min((o.matrix_world @ vv.co).z for o in mesh_objs for vv in o.data.vertices)
    rig.location.z -= zmin_pre
    bpy.context.view_layer.update()

    # accessories: created after stance bake + ground shift so hand/ground placement is correct
    parts = []
    for l in v.get("luggage", []):
        pass
    add_luggage(parts, rig, v)
    if v.get("headgear"):
        add_headgear(parts, rig, str(v["headgear"]))
    for p in parts:
        if p.name not in bpy.data.objects:
            p.parent = rig

    # join everything into body so the GLB has one skinned mesh + one armature
    if clothes_obj:
        pass
    # Make sure body's armature modifier exists and is the only one on active
    activate(body)
    for o in mesh_objs + parts:
        if o.name in bpy.data.objects and o.type == 'MESH':
            o.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()
    body = bpy.context.active_object
    body.name = "PedestrianMesh"
    for m in list(body.modifiers):
        if m.type != 'ARMATURE':
            body.modifiers.remove(m)
    if not any(m.type == 'ARMATURE' for m in body.modifiers):
        mod = body.modifiers.new("Armature", "ARMATURE")
        mod.object = rig
    # normalise minimum foot height to 0
    zmin = min((body.matrix_world @ vv.co).z for vv in body.data.vertices)
    zmax = max((body.matrix_world @ vv.co).z for vv in body.data.vertices)
    if abs(zmin) > 0.015:
        # body is parented to rig: moving the rig shifts the whole character exactly once
        rig.location.z -= zmin
    # skeletal data for runtime
    rest_hand_l = tuple(round(x, 3) for x in (rig.matrix_world @ rig.data.bones["hand_l"].head_local))
    rest_hand_r = tuple(round(x, 3) for x in (rig.matrix_world @ rig.data.bones["hand_r"].head_local))

    # clean unused datablocks so images from prior variants do not leak into the GLB
    for img in list(bpy.data.images):
        if img.users == 0:
            bpy.data.images.remove(img)
    for mat in list(bpy.data.materials):
        if mat.users == 0:
            bpy.data.materials.remove(mat)

    tris = tri_count(body)
    height_m = round(zmax - zmin, 3)
    glb_name = v["id"] + ".glb"
    glb_path = os.path.join(OUT_DIR, glb_name)
    deselect_all()
    rig.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.export_scene.gltf(
        filepath=glb_path, export_format='GLB', use_selection=True, export_apply=False,
        export_animations=False, export_image_format='AUTO', export_yup=True, export_skins=True,
        export_morph=False, export_def_bones=True, export_texcoords=True, export_normals=True,
        export_tangents=False,
    )
    kb = os.path.getsize(glb_path) // 1024
    print("[ped] built %s | tris=%d | height=%.2fm | %d KB | %.1fs" % (v["id"], tris, height_m, kb, time.time() - t0), flush=True)
    return {
        "id": v["id"], "label": v["label"], "role": v["role"], "file": glb_name,
        "height_m": height_m, "tris": tris, "file_kb": kb,
        "carry": v.get("carry", "none"),
        "luggage": [str(x.get("type", "")) for x in v.get("luggage", [])],
        "headgear": v.get("headgear", ""), "hand_l": rest_hand_l, "hand_r": rest_hand_r,
    }


def main():
    manifest_path = os.path.join(OUT_DIR, "manifest.json")
    only = None
    for i, a in enumerate(sys.argv):
        if a == "--only" and i + 1 < len(sys.argv):
            only = set(sys.argv[i + 1].split(","))
    results = []
    for idx, v in enumerate(LIB["variants"]):
        if only and v["id"] not in only:
            # keep old manifest entries when building a subset
            if os.path.exists(manifest_path):
                try:
                    old = json.load(open(manifest_path, "r", encoding="utf-8"))
                    for ent in old.get("variants", []):
                        if ent.get("id") == v["id"]:
                            results.append(ent)
                except Exception:
                    pass
            continue
        try:
            results.append(build_variant(v, idx))
        except Exception as e:
            import traceback
            traceback.print_exc()
            print("[ped] FAILED", v["id"], repr(e), flush=True)
            raise
    results.sort(key=lambda e: [x["id"] for x in LIB["variants"]].index(e["id"]))
    catalog = {
        "version": 1,
        "generator": "MakeHuman hm08 via MPFB2 2.0.18 (Blender 4.2) + procedural 2000s accessories",
        "note": "2000年代东亚行人库：朴素旧衣、大包小包、沧桑肤色；role 供 Godot 行人系统按场合挑选。",
        "source_licenses": {
            "makehuman_assets": "MakeHuman community assets, CC0 (see LICENSE.ASSETS.md in the MakeHuman asset repo)",
            "mpfb2": "MPFB2 code, GPL-3.0 (used only as an offline generation tool; no MPFB code ships in the game)",
        },
        "variants": results,
    }
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump(catalog, f, ensure_ascii=False, indent=2)
    # copy runtime catalogue next to the GLBs so Godot can read metadata without the source folder
    with open(os.path.join(OUT_DIR, "catalog.json"), "w", encoding="utf-8") as f:
        json.dump(catalog, f, ensure_ascii=False, indent=2)
    print("[ped] wrote catalog with %d variants -> %s" % (len(results), OUT_DIR))
    # Use the same external Python + Pillow environment as prep_textures.py.
    subprocess.run([os.environ.get("PED_PYTHON", "python"), os.path.join(HERE, "fit_pedestrians.py")], check=True)

if __name__ == "__main__":
    main()



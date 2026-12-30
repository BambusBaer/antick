"""Baut Ameise und Zangen in Blender und exportiert sie als glTF.

Aufruf im Projektordner:  blender --background --python tools/build_ant.py
Alternativ mit dem Python-Paket "bpy":  python tools/build_ant.py
"""
import math
import os

import bpy  # muss vor bmesh geladen werden
import bmesh
from mathutils import Matrix, Quaternion, Vector

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "models")
FPS = 24
# Die Ameise schaut in Blender nach +Y, das wird in Godot zu -Z (vorne).
LEGS = {"1": 0.15, "2": 0.0, "3": -0.14}
SIDES = {"L": -1, "R": 1}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = FPS


def material(name, color, roughness):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    return mat


def materials():
    return [
        material("Chitin", (0.42, 0.09, 0.03), 0.35),
        material("Dunkel", (0.07, 0.02, 0.015), 0.4),
        material("Auge", (0.95, 0.95, 0.9), 0.15),
        material("Pupille", (0.01, 0.01, 0.01), 0.1),
    ]


class Body:
    """Sammelt Einzelteile; jedes Teil haengt starr an genau einem Knochen."""

    def __init__(self):
        self.bm = bmesh.new()
        self.groups = []
        self.layer = self.bm.verts.layers.deform.verify()

    def _tag(self, verts, bone, mat):
        if bone not in self.groups:
            self.groups.append(bone)
        index = self.groups.index(bone)
        for v in verts:
            v[self.layer][index] = 1.0
        for face in {f for v in verts for f in v.link_faces}:
            face.material_index = mat
            face.smooth = True

    def ellipsoid(self, center, radii, bone, mat=0, segments=20):
        m = Matrix.Translation(center) @ Matrix.Diagonal((*radii, 1.0))
        made = bmesh.ops.create_uvsphere(
            self.bm, u_segments=segments, v_segments=max(6, segments // 2), radius=1.0, matrix=m)
        self._tag(made["verts"], bone, mat)

    def tube(self, points, radii, bone, mat=0, sides=10):
        points = [Vector(p) for p in points]
        rings = []
        for i, p in enumerate(points):
            tangent = (points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]).normalized()
            helper = Vector((0, 0, 1)) if abs(tangent.z) < 0.9 else Vector((0, 1, 0))
            a = tangent.cross(helper).normalized()
            b = tangent.cross(a)
            rings.append([self.bm.verts.new(
                p + (a * math.cos(t) + b * math.sin(t)) * radii[i])
                for t in (2 * math.pi * k / sides for k in range(sides))])
        for r0, r1 in zip(rings, rings[1:]):
            for k in range(sides):
                n = (k + 1) % sides
                self.bm.faces.new((r0[k], r0[n], r1[n], r1[k]))
        self.bm.faces.new(rings[0][::-1])
        self.bm.faces.new(rings[-1])
        self._tag([v for r in rings for v in r], bone, mat)

    def finish(self, name, mats):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        for m in mats:
            mesh.materials.append(m)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        for g in self.groups:
            obj.vertex_groups.new(name=g)
        return obj


def mandible(body, s, origin, bone):
    ox, oy, oz = origin
    curve = [(0, 0, 0), (0.1, 0.09, 0), (0.13, 0.2, 0), (0.09, 0.31, 0), (0.0, 0.38, 0)]
    pts = [(ox + s * x, oy + y, oz + z) for x, y, z in curve]
    body.tube(pts, [0.055, 0.05, 0.042, 0.03, 0.006], bone, 1)
    body.tube([(ox + s * 0.12, oy + 0.2, oz), (ox + s * 0.05, oy + 0.24, oz)], [0.03, 0.005], bone, 1)


def leg_points(s, y):
    hip = Vector((s * 0.12, y, 0.38))
    knee = Vector((s * 0.42, y * 2.4, 0.64))
    foot = Vector((s * 0.72, y * 4.2, 0.02))
    return hip, knee, foot


def build_mesh():
    b = Body()
    b.ellipsoid((0, 0, 0.42), (0.16, 0.26, 0.15), "thorax")
    b.ellipsoid((0, -0.25, 0.42), (0.07, 0.08, 0.08), "thorax", 1, 12)
    b.ellipsoid((0, -0.58, 0.47), (0.26, 0.36, 0.24), "gaster")
    b.ellipsoid((0, 0.42, 0.48), (0.21, 0.2, 0.18), "head")
    for side, s in SIDES.items():
        b.ellipsoid((s * 0.13, 0.52, 0.59), (0.085, 0.075, 0.09), "head", 2, 16)
        b.ellipsoid((s * 0.135, 0.58, 0.605), (0.04, 0.025, 0.05), "head", 3, 12)
        b.tube([(s * 0.07, 0.5, 0.64), (s * 0.16, 0.6, 0.86)], [0.022, 0.017], "antenna." + side, 1)
        b.ellipsoid((s * 0.16, 0.6, 0.86), (0.024,) * 3, "antenna." + side, 1, 8)
        b.tube([(s * 0.16, 0.6, 0.86), (s * 0.25, 0.86, 0.84)], [0.017, 0.026], "antenna." + side, 1)
        mandible(b, s, (s * 0.09, 0.57, 0.4), "mandible." + side)
        for n, y in LEGS.items():
            hip, knee, foot = leg_points(s, y)
            b.tube([hip, hip.lerp(knee, 0.5), knee], [0.045, 0.052, 0.035], f"femur{n}.{side}", 0)
            b.ellipsoid(knee, (0.042,) * 3, f"tibia{n}.{side}", 1, 10)
            b.tube([knee, foot], [0.034, 0.014], f"tibia{n}.{side}", 1)
    return b.finish("Ameise", materials())


def build_rig():
    arm = bpy.data.armatures.new("Skelett")
    rig = bpy.data.objects.new("Skelett", arm)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")

    def bone(name, head, tail, parent=None, deform=True):
        e = arm.edit_bones.new(name)
        e.head, e.tail = head, tail
        e.use_deform = deform
        if parent:
            e.parent = arm.edit_bones[parent]

    bone("root", (0, 0, 0), (0, 0.2, 0), deform=False)
    bone("thorax", (0, -0.2, 0.42), (0, 0.2, 0.42), "root")
    bone("head", (0, 0.25, 0.45), (0, 0.6, 0.48), "thorax")
    bone("gaster", (0, -0.27, 0.42), (0, -0.9, 0.47), "thorax")
    # Befestigungspunkt fuer Waffen auf dem Ruecken.
    bone("back", (0, 0, 0.58), (0, 0.15, 0.58), "thorax", deform=False)
    for side, s in SIDES.items():
        bone("antenna." + side, (s * 0.07, 0.5, 0.64), (s * 0.16, 0.6, 0.86), "head")
        bone("mandible." + side, (s * 0.09, 0.57, 0.4), (s * 0.12, 0.8, 0.4), "head")
        for n, y in LEGS.items():
            hip, knee, foot = leg_points(s, y)
            bone(f"femur{n}.{side}", hip, knee, "thorax")
            bone(f"tibia{n}.{side}", knee, foot, f"femur{n}.{side}")
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def rotate(rig, name, frame, x=0.0, y=0.0, z=0.0):
    """Drehung in Grad um die Achsen der ganzen Ameise statt um die des Knochens."""
    pb = rig.pose.bones[name]
    pb.rotation_mode = "QUATERNION"
    rest = pb.bone.matrix_local.to_quaternion()
    q = Quaternion((0, 0, 1), math.radians(z)) @ Quaternion((0, 1, 0), math.radians(y)) \
        @ Quaternion((1, 0, 0), math.radians(x))
    pb.rotation_quaternion = rest.inverted() @ q @ rest
    pb.keyframe_insert("rotation_quaternion", frame=frame)


def animation(rig, name, length, pose):
    rig.animation_data_create()
    rig.animation_data.action = bpy.data.actions.new(name)
    steps = 8
    for i in range(steps + 1):
        pose(rig, 1 + length * i / steps, i / steps)
    action = rig.animation_data.action
    track = rig.animation_data.nla_tracks.new()
    track.name = name
    track.strips.new(name, 1, action)
    rig.animation_data.action = None
    for pb in rig.pose.bones:
        pb.rotation_quaternion = (1, 0, 0, 0)


def wave(t, offset=0.0):
    return math.sin(2 * math.pi * (t + offset))


def pose_walk(rig, frame, t):
    for side, s in SIDES.items():
        for n in LEGS:
            # Dreifussgang: immer drei Beine am Boden.
            first = (side == "L") == (n != "2")
            phase = 2 * math.pi * (t + (0 if first else 0.5))
            swing = 20 * math.cos(phase)
            lift = max(0.0, -math.sin(phase))
            rotate(rig, f"femur{n}.{side}", frame, z=s * swing, y=-s * 20 * lift)
            rotate(rig, f"tibia{n}.{side}", frame, y=s * 8 * lift)
        rotate(rig, "antenna." + side, frame, x=6 * wave(2 * t, 0.2 * s), z=5 * wave(t))
        rotate(rig, "mandible." + side, frame, z=0)
    rotate(rig, "thorax", frame, z=2.5 * wave(t))
    rotate(rig, "head", frame, z=-3 * wave(t), x=2 * wave(2 * t))
    rotate(rig, "gaster", frame, z=5 * wave(t, 0.1), x=2 * wave(2 * t))


def pose_idle(rig, frame, t):
    for side, s in SIDES.items():
        for n in LEGS:
            rotate(rig, f"femur{n}.{side}", frame)
            rotate(rig, f"tibia{n}.{side}", frame)
        rotate(rig, "antenna." + side, frame, x=9 * wave(t, 0.25 * s), z=8 * wave(2 * t, 0.1 * s))
        rotate(rig, "mandible." + side, frame, z=-s * 5 * (1 + wave(t)))
    rotate(rig, "thorax", frame)
    rotate(rig, "head", frame, x=2 * wave(t), z=4 * wave(t, 0.3))
    rotate(rig, "gaster", frame, x=3 * wave(t))


def pose_bite(rig, frame, t):
    opening = math.sin(math.pi * min(t / 0.5, 1.0)) * 38 - (12 if 0.45 < t < 0.8 else 0)
    for side, s in SIDES.items():
        rotate(rig, "mandible." + side, frame, z=-s * opening)
        rotate(rig, "antenna." + side, frame, x=15 * math.sin(math.pi * t))
    rotate(rig, "head", frame, x=-10 * math.sin(math.pi * t))


def export(name, animated):
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(OUT, name), export_format="GLB", export_yup=True,
        export_animations=animated, export_animation_mode="NLA_TRACKS",
        export_force_sampling=True)


def main():
    os.makedirs(OUT, exist_ok=True)
    reset()
    obj, rig = build_mesh(), build_rig()
    obj.parent = rig
    obj.modifiers.new("Skelett", "ARMATURE").object = rig
    animation(rig, "laufen", 16, pose_walk)
    animation(rig, "warten", 48, pose_idle)
    animation(rig, "beissen", 10, pose_bite)
    export("ameise.glb", True)

    # Einzelne Zangen fuer die Ego-Ansicht, Drehpunkt jeweils am Ansatz.
    reset()
    mats = materials()
    for side, s in SIDES.items():
        b = Body()
        mandible(b, s, (0, 0, 0), "zange")
        b.finish("Zange" + side, mats).vertex_groups.clear()
    export("zangen.glb", False)


main()

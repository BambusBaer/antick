"""Gemeinsame Helfer fuer die Modell-Skripte."""
import math
import os

import bpy  # muss vor bmesh geladen werden
import bmesh
from mathutils import Matrix, Quaternion, Vector

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "models")
FPS = 24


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


def export(name, animated):
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(OUT, name), export_format="GLB", export_yup=True,
        export_animations=animated, export_animation_mode="NLA_TRACKS",
        export_force_sampling=True)

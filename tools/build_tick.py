"""Baut die Zecke in Blender und exportiert sie als glTF.

Aufruf im Projektordner:  blender --background --python tools/build_tick.py
Der Knochen "sack" wird im Spiel vergroessert, wenn die Zecke Blut saugt.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
from blender_common import Body, animation, export, material, reset, rotate, wave  # noqa: E402

LEGS = {"1": 0.2, "2": 0.09, "3": -0.03, "4": -0.15}
SIDES = {"L": -1, "R": 1}


def leg_points(s, y):
    hip = Vector((s * 0.12, y, 0.16))
    knee = Vector((s * 0.36, y * 2.0, 0.34))
    foot = Vector((s * 0.55, y * 3.1, 0.0))
    return hip, knee, foot


def build_mesh():
    b = Body()
    b.ellipsoid((0, -0.12, 0.2), (0.27, 0.34, 0.13), "sack", 0)
    b.ellipsoid((0, 0.05, 0.25), (0.17, 0.17, 0.1), "koerper", 1)
    b.ellipsoid((0, 0.27, 0.17), (0.1, 0.09, 0.07), "kopf", 1, 14)
    # Stechruessel mit Widerhaken.
    b.tube([(0, 0.32, 0.16), (0, 0.5, 0.12)], [0.035, 0.008], "kopf", 1)
    for s in (-1, 1):
        b.tube([(s * 0.05, 0.32, 0.16), (s * 0.07, 0.44, 0.15)], [0.024, 0.016], "kopf", 1)
        b.ellipsoid((s * 0.08, 0.29, 0.235), (0.05, 0.045, 0.05), "kopf", 2, 14)
        b.ellipsoid((s * 0.075, 0.33, 0.24), (0.02, 0.012, 0.024), "kopf", 3, 10)
        # Boese Augenbrauen.
        b.tube([(s * 0.025, 0.345, 0.262), (s * 0.125, 0.315, 0.305)], [0.014, 0.014], "kopf", 1, 6)
    for side, s in SIDES.items():
        for n, y in LEGS.items():
            hip, knee, foot = leg_points(s, y)
            b.tube([hip, knee], [0.032, 0.026], f"schenkel{n}.{side}", 1, 8)
            b.ellipsoid(knee, (0.03,) * 3, f"schiene{n}.{side}", 1, 8)
            b.tube([knee, foot], [0.025, 0.009], f"schiene{n}.{side}", 1, 8)
    return b.finish("Zecke", [
        material("Sack", (0.42, 0.33, 0.27), 0.25), material("Panzer", (0.1, 0.045, 0.03), 0.4),
        material("Auge", (0.95, 0.9, 0.55), 0.15), material("Pupille", (0.35, 0.0, 0.0), 0.2)])


def build_rig():
    arm = bpy.data.armatures.new("Skelett")
    rig = bpy.data.objects.new("Skelett", arm)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")

    def bone(name, head, tail, parent=None):
        e = arm.edit_bones.new(name)
        e.head, e.tail = head, tail
        if parent:
            e.parent = arm.edit_bones[parent]

    bone("koerper", (0, 0, 0.18), (0, 0.2, 0.18))
    bone("kopf", (0, 0.2, 0.17), (0, 0.4, 0.17), "koerper")
    bone("sack", (0, 0.1, 0.18), (0, -0.4, 0.18), "koerper")
    for side, s in SIDES.items():
        for n, y in LEGS.items():
            hip, knee, foot = leg_points(s, y)
            bone(f"schenkel{n}.{side}", hip, knee, "koerper")
            bone(f"schiene{n}.{side}", knee, foot, f"schenkel{n}.{side}")
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def pose_walk(rig, frame, t):
    for side, s in SIDES.items():
        for n in LEGS:
            phase = 2 * math.pi * (t + (0 if (side == "L") == (int(n) % 2 == 0) else 0.5))
            lift = max(0.0, -math.sin(phase))
            rotate(rig, f"schenkel{n}.{side}", frame, z=s * 22 * math.cos(phase), y=-s * 24 * lift)
            rotate(rig, f"schiene{n}.{side}", frame, y=s * 10 * lift)
    rotate(rig, "koerper", frame, y=4 * wave(t))
    rotate(rig, "kopf", frame, z=7 * wave(t))


def pose_suck(rig, frame, t):
    for side, s in SIDES.items():
        for n in LEGS:
            rotate(rig, f"schenkel{n}.{side}", frame, y=s * (26 + 5 * wave(t, 0.1 * int(n))))
            rotate(rig, f"schiene{n}.{side}", frame, y=s * 22)
    rotate(rig, "koerper", frame, x=-8 + 5 * wave(2 * t))
    rotate(rig, "kopf", frame, x=-14 + 8 * wave(2 * t))


def main():
    reset()
    obj, rig = build_mesh(), build_rig()
    obj.parent = rig
    obj.modifiers.new("Skelett", "ARMATURE").object = rig
    animation(rig, "krabbeln", 10, pose_walk)
    animation(rig, "saugen", 24, pose_suck)
    export("zecke.glb", True)


main()

"""Baut Kokon, Brut, Lager, Baenke, Rohstoffe und Speer in Blender.

Aufruf im Projektordner:  blender --background --python tools/build_props.py
"""
import math
import os
import random
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
from blender_common import Body, export, material, reset  # noqa: E402

COLORS = {
    "Seide": ((0.5, 0.43, 0.3), 0.9), "Brut": ((0.62, 0.5, 0.33), 0.45),
    "Holz": ((0.36, 0.2, 0.1), 0.85), "Rinde": ((0.2, 0.11, 0.06), 0.9),
    "Stein": ((0.42, 0.42, 0.45), 0.8), "Blatt": ((0.2, 0.5, 0.1), 0.6),
    "Harz": ((0.95, 0.5, 0.05), 0.08), "Blut": ((0.6, 0.02, 0.03), 0.12),
    "Dorn": ((0.75, 0.66, 0.42), 0.4), "Pilz": ((0.3, 0.9, 0.7), 0.5),
    "Chitin": ((0.42, 0.09, 0.03), 0.3), "Metall": ((0.12, 0.12, 0.14), 0.35),
}


class Prop(Body):
    def __init__(self, *names):
        super().__init__()
        self.names = names

    def ball(self, center, radii, mat, segments=16):
        self.ellipsoid(center, radii, "x", self.names.index(mat), segments)

    def rod(self, points, radii, mat, sides=10):
        self.tube(points, radii, "x", self.names.index(mat), sides)

    def save(self, name):
        obj = self.finish(name, [material(n, *COLORS[n]) for n in self.names])
        obj.vertex_groups.clear()
        export(name.lower() + ".glb", False)
        reset()


def kokon():
    p = Prop("Seide", "Brut")
    n = 9
    heights = [1.5 * i / (n - 1) for i in range(n)]
    p.rod([(0, 0, h) for h in heights],
          [0.12 + 0.44 * math.sin(math.pi * (0.06 + 0.88 * i / (n - 1))) for i in range(n)], "Seide", 18)
    # Umwickelte Faeden.
    for k in range(5):
        pts, h0 = [], 0.2 + k * 0.24
        for i in range(17):
            a = 2 * math.pi * i / 16
            h = h0 + 0.09 * math.sin(a + k)
            r = 0.13 + 0.44 * math.sin(math.pi * (0.06 + 0.88 * h / 1.5))
            pts.append((r * math.cos(a), r * math.sin(a), h))
        p.rod(pts, [0.022] * 17, "Brut", 6)
    p.save("Kokon")


def brut():
    p = Prop("Brut", "Seide")
    rng = random.Random(4)
    for i in range(16):
        ring = 0 if i < 9 else (1 if i < 14 else 2)
        a = 2 * math.pi * i / (9, 5, 2)[ring] + ring
        r = (0.95, 0.5, 0.15)[ring]
        p.ball((r * math.cos(a), r * math.sin(a), 0.25 + ring * 0.32),
               (0.27, 0.27, 0.34 + 0.08 * rng.random()), "Brut" if i % 3 else "Seide", 14)
    p.save("Brut")


def lager():
    p = Prop("Holz", "Rinde", "Blatt")
    n = 14
    for i in range(n):
        a = 2 * math.pi * i / n
        p.rod([(0.75 * math.cos(a), 0.75 * math.sin(a), 0), (0.85 * math.cos(a), 0.85 * math.sin(a), 0.7)],
              [0.13, 0.11], "Holz" if i % 2 else "Rinde", 8)
    p.ball((0, 0, 0.3), (0.75, 0.75, 0.14), "Blatt")
    p.save("Lager")


def waffenbank():
    p = Prop("Holz", "Rinde", "Stein", "Metall", "Dorn")
    for x in (-0.6, 0.6):
        for y in (-0.28, 0.28):
            p.rod([(x, y, 0), (x * 0.95, y * 0.9, 0.6)], [0.07, 0.06], "Rinde", 8)
    for y in (-0.26, 0, 0.26):
        p.rod([(-0.85, y, 0.66), (0.85, y, 0.66)], [0.14, 0.14], "Holz", 10)
    p.ball((0.4, 0, 0.9), (0.26, 0.18, 0.14), "Stein", 10)
    p.rod([(-0.6, -0.1, 0.84), (0.05, 0.12, 0.84)], [0.03, 0.03], "Rinde", 8)
    p.rod([(0.05, 0.12, 0.84), (0.25, 0.19, 0.84)], [0.06, 0.004], "Dorn", 8)
    for x in (-0.5, -0.2, 0.1):
        p.rod([(x, 0.4, 0.5), (x, 0.42, 1.4)], [0.025, 0.025], "Rinde", 6)
        p.rod([(x, 0.42, 1.4), (x, 0.42, 1.65)], [0.055, 0.004], "Dorn", 8)
    p.save("Waffenbank")


def kochstelle():
    p = Prop("Stein", "Metall", "Blut", "Harz", "Blatt")
    for i in range(9):
        a = 2 * math.pi * i / 9
        p.ball((0.6 * math.cos(a), 0.6 * math.sin(a), 0.1), (0.2, 0.16, 0.15), "Stein", 10)
    for i in range(5):
        a = 2 * math.pi * i / 5
        p.rod([(0.2 * math.cos(a), 0.2 * math.sin(a), 0), (0.12 * math.cos(a), 0.12 * math.sin(a), 0.35)],
              [0.1, 0.01], "Harz", 8)
    p.rod([(0, 0, 0.4), (0, 0, 0.48), (0, 0, 0.7), (0, 0, 0.95), (0, 0, 1.0)],
          [0.2, 0.38, 0.46, 0.4, 0.44], "Metall", 18)
    p.ball((0, 0, 0.98), (0.4, 0.4, 0.05), "Blut")
    p.ball((0.12, 0.1, 1.02), (0.12, 0.07, 0.03), "Blatt", 8)
    p.save("Kochstelle")


def rohstoffe():
    p = Prop("Blatt", "Rinde")
    for i in range(6):
        a = 2 * math.pi * i / 6
        c, s = math.cos(a), math.sin(a)
        p.rod([(0, 0, 0), (0.35 * c, 0.35 * s, 0.75), (1.0 * c, 1.0 * s, 1.05)], [0.06, 0.05, 0.02], "Rinde", 6)
        p.ball((0.75 * c, 0.75 * s, 0.98), (0.3, 0.3, 0.05), "Blatt", 12)
    p.save("Blattstelle")

    p = Prop("Rinde", "Harz")
    p.rod([(0, 0, 0), (0.05, 0, 0.8), (0, 0.05, 1.7)], [0.5, 0.36, 0.28], "Rinde", 12)
    for i, (h, size) in enumerate(((0.3, 0.26), (0.65, 0.2), (0.9, 0.24), (1.25, 0.16), (0.12, 0.3))):
        a = i * 1.9
        p.ball((0.4 * math.cos(a), 0.4 * math.sin(a), h), (size, size, size * 1.3), "Harz", 14)
    p.save("Harzstelle")

    p = Prop("Stein")
    rng = random.Random(9)
    for i in range(9):
        a, r = i * 2.4, 0.18 * math.sqrt(i) * 1.6
        size = 0.42 - 0.03 * i
        p.ball((r * math.cos(a), r * math.sin(a), size * 0.6),
               (size, size * (0.75 + 0.3 * rng.random()), size * 0.8), "Stein", 9)
    p.save("Kieselstelle")

    p = Prop("Chitin")
    p.ball((0, 0, 0.12), (0.2, 0.14, 0.06), "Chitin", 10)
    p.ball((0.08, 0.05, 0.2), (0.13, 0.1, 0.05), "Chitin", 10)
    p.save("Chitinstueck")

    p = Prop("Blut")
    p.ball((0, 0, 0.16), (0.13, 0.13, 0.14), "Blut", 14)
    p.rod([(0, 0, 0.24), (0, 0, 0.4)], [0.095, 0.005], "Blut", 14)
    p.save("Blutstropfen")


def speer():
    # Spitze zeigt nach +Y, im Spiel also nach vorne.
    p = Prop("Holz", "Dorn", "Rinde")
    p.rod([(0, -0.7, 0), (0, 0.45, 0)], [0.028, 0.026], "Holz", 8)
    p.rod([(0, 0.4, 0), (0, 0.85, 0)], [0.065, 0.004], "Dorn", 10)
    for y in (0.36, 0.41, 0.46):
        p.ball((0, y, 0), (0.05, 0.022, 0.05), "Rinde", 10)
    p.save("Speer")


def leuchtpilz():
    p = Prop("Seide", "Pilz")
    for x, y, h, r in ((0, 0, 0.8, 0.36), (0.35, 0.1, 0.45, 0.22), (-0.2, 0.3, 0.35, 0.17)):
        p.rod([(x, y, 0), (x, y, h)], [0.08, 0.055], "Seide", 10)
        p.rod([(x, y, h - 0.06), (x, y, h), (x, y, h + r * 0.45), (x, y, h + r * 0.6)],
              [r * 0.7, r, r * 0.6, 0.02], "Pilz", 16)
    p.save("Leuchtpilz")


reset()
for build in (kokon, brut, lager, waffenbank, kochstelle, rohstoffe, speer, leuchtpilz):
    build()

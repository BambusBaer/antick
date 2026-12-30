"""Erzeugt die Geraeusche des Spiels als WAV, nur mit der Standardbibliothek.

Aufruf im Projektordner:  python3 tools/build_sounds.py
"""
import array
import math
import os
import random
import wave

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds")
RATE = 22050
rng = random.Random(1)


def save(name, seconds, sample):
    total = int(seconds * RATE)
    data = [sample(i / RATE, i / total) for i in range(total)]
    peak = max(map(abs, data))
    pcm = array.array("h", (int(v / peak * 26000) for v in data))
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(pcm.tobytes())


class Tone:
    """Ton mit gleitender Hoehe; die Phase laeuft mit, damit nichts knackt."""

    def __init__(self):
        self.phase = 0.0

    def __call__(self, frequency, harmonics=1):
        self.phase += 2 * math.pi * frequency / RATE
        return sum(math.sin(self.phase * k) / k for k in range(1, harmonics + 1))


class Noise:
    def __init__(self, smooth):
        self.value, self.smooth = 0.0, smooth

    def __call__(self):
        self.value += (rng.uniform(-1, 1) - self.value) * self.smooth
        return self.value


def main():
    os.makedirs(OUT, exist_ok=True)
    voices, breath = [Tone(), Tone(), Tone()], Noise(0.2)

    def howl(t, p):
        rise = 210 + 330 * math.sin(math.pi * min(p * 1.25, 1.0)) ** 0.7
        wobble = 1 + 0.02 * math.sin(2 * math.pi * 6 * t)
        level = min(p * 8, 1.0) * min((1 - p) * 3, 1.0)
        return level * (sum(v(rise * wobble * d, 4) for v, d in zip(voices, (1, 1.013, 1.5))) + breath())

    save("heulschrei", 3.2, howl)
    grit = Noise(0.35)
    save("graben", 0.22, lambda t, p: grit() * (1 - p) ** 2 * (0.6 + 0.4 * math.sin(2 * math.pi * 38 * t)))
    snap, click = Tone(), Noise(0.8)
    save("treffer", 0.16, lambda t, p: (snap(240 - 150 * p, 3) + click()) * (1 - p) ** 3)
    pop, wet = Tone(), Noise(0.25)
    save("platzen", 0.45, lambda t, p: (pop(170 * (1 - p) + 40, 2) * 0.7 + 2 * wet()) * (1 - p) ** 2)
    ding = Tone()
    save("sammeln", 0.2, lambda t, p: ding(620 if p < 0.4 else 930) * (1 - p) ** 1.5)
    slurp = Tone()
    save("saugen", 0.5, lambda t, p: slurp(130 + 90 * p + 25 * math.sin(2 * math.pi * 17 * t), 3)
         * math.sin(math.pi * p))
    build = Tone()
    save("fertig", 0.6, lambda t, p: build((392, 523, 659, 784)[min(int(p * 4), 3)], 2) * (1 - p))
    ouch = Tone()
    save("aua", 0.3, lambda t, p: ouch(720 - 380 * p, 4) * (1 - p))
    deep, deeper, rasp = Tone(), Tone(), Noise(0.3)

    def demon(t, p):
        # "Ha ha ha": kurze Stoesse, die immer tiefer werden.
        beat = (t * 4.2) % 1.0
        burst = math.sin(math.pi * min(beat / 0.7, 1.0)) ** 0.6 if beat < 0.7 else 0.0
        pitch = 150 - 75 * p - 25 * beat
        voice = deep(pitch, 9) + deeper(pitch * 0.503, 7)
        return burst * min((1 - p) * 4, 1.0) * (voice + 1.6 * rasp())

    save("daemonenlachen", 3.6, demon)
    scratch = Noise(0.6)
    # Viele kleine Beinchen: unregelmaessige, trockene Klicks.
    steps = [i / 14 + rng.uniform(-0.02, 0.02) for i in range(14)]

    def crawl(t, p):
        level = sum(math.exp(-(t - s) * 220) for s in steps if 0 <= t - s < 0.03)
        return scratch() * level

    save("krabbeln", 1.0, crawl)


main()

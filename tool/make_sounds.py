"""Cuts the sounds of the game, assets/sounds, out of three recordings.

All of them are in the public domain (CC0). Put them in one folder:

  kenney_casino-audio.zip  opengameart.org/content/54-casino-sound-effects-cards-dice-chips
  kanun.mp3                freesound.org/people/barisbozkurt/sounds/211133
  crowd.mp3                freesound.org/people/moxobna/sounds/32260

Run from the project folder with Python, numpy and av (pip install numpy av):
python tool/make_sounds.py FOLDER
"""

import io
import random
import sys
import zipfile
from pathlib import Path

import av
import numpy as np

RATE = 48000
SOURCE = Path(sys.argv[1])
TARGET = Path("assets/sounds")


def load(file, layout="mono"):
    with av.open(file) as box:
        change = av.AudioResampler("fltp", layout, RATE)
        parts = [f.to_ndarray() for frame in box.decode(audio=0)
                 for f in change.resample(frame)]
        parts += [f.to_ndarray() for f in change.resample(None)]
    return np.concatenate(parts, 1)


def save(name, sound, peak, bitrate=64000):
    sound = np.atleast_2d(sound)
    sound = sound * peak / abs(sound).max()
    layout = "mono" if len(sound) == 1 else "stereo"
    with av.open(str(TARGET / f"{name}.ogg"), "w", format="ogg") as box:
        stream = box.add_stream("libopus", rate=RATE, layout=layout)
        stream.cctx.bit_rate = bitrate
        data = np.ascontiguousarray(sound.T.reshape(1, -1), np.float32)
        frame = av.AudioFrame.from_ndarray(data, "flt", layout)
        frame.sample_rate = RATE
        for f in [frame, None]:
            for packet in stream.encode(f):
                box.mux(packet)


def at(seconds):
    return round(seconds * RATE)


def fade(sound, begin=0.004, end=0.02):
    sound = sound.copy()
    n, m = at(begin), at(end)
    sound[..., :n] *= np.linspace(0, 1, n)
    sound[..., -m:] *= np.linspace(1, 0, m) ** 2
    return sound


def mix(parts):
    """[parts] are (second, volume, sound)."""
    out = np.zeros(max(at(t) + len(s) for t, _, s in parts))
    for t, volume, s in parts:
        out[at(t):at(t) + len(s)] += volume * s
    return out


def cards():
    pack = zipfile.ZipFile(SOURCE / "kenney_casino-audio.zip")

    def get(name):
        sound = load(io.BytesIO(pack.read(f"Audio/{name}.ogg")))[0]
        loud = np.flatnonzero(abs(sound) > 0.02 * abs(sound).max())
        # Heard the moment the card is seen: most of the movement before the
        # card touches the table is left out.
        hit = np.argmax(abs(sound) > 0.5 * abs(sound).max())
        sound = sound[max(loud[0], hit - at(0.03)):loud[-1]]
        return fade(sound / abs(sound).max(), 0.01)

    for i in range(1, 5):
        save(f"card{i}", get(f"card-place-{i}"), 0.8)
    for i in range(1, 4):
        save(f"take{i}", get(f"card-shove-{i}"), 0.6)
    # One card after the other, in the rhythm of Deal in table_view.dart.
    slides = [get(f"card-slide-{i}") for i in range(1, 9)]
    r = random.Random(7)
    save("deal", mix([
        (i / 31 * (1 - 0.17) * 1.9, r.uniform(0.6, 1), r.choice(slides))
        for i in range(32)
    ]), 0.6)


def kanun():
    tape = load(str(SOURCE / "kanun.mp3"))[0]
    # Where each note begins on the tape.
    begins = {"E6": 9.74, "C6": 13.95, "Bb5": 17.98, "A5": 20.27,
              "G5": 24.73, "F5": 29.47, "E5": 31.82}

    def note(name, length):
        a = at(begins[name] - 0.1)
        sound = tape[a:a + at(0.5)]
        # The very moment the string is plucked.
        a += int(np.argmax(abs(sound) > 0.25 * abs(sound).max())) - at(0.004)
        sound = tape[a:a + at(length)]
        return fade(sound / abs(sound).max(), end=length * 0.6)

    def tune(name, notes, peak, wait=0.0):
        save(name, mix([(0, 0, np.zeros(at(wait) + 1))] + [
            (wait + t, v, note(n, length)) for t, v, n, length in notes
        ]), peak)

    # After the sound of the card that was played just before.
    tune("turn", [(0, 0.7, "G5", 0.7), (0.11, 1, "C6", 1.0)], 0.45, wait=0.22)
    tune("message", [(0, 0.8, "C6", 0.5), (0.09, 1, "E6", 0.7)], 0.4)
    tune("join", [(0, 0.8, "F5", 0.6), (0.1, 0.9, "A5", 0.7),
                  (0.2, 1, "C6", 1.0)], 0.5)
    tune("refuse", [(0, 1, "F5", 0.16), (0.012, 1, "E5", 0.16),
                    (0.14, 0.8, "E5", 0.22)], 0.5)
    # While the mode is shown: it rises, and stays open like a question.
    tune("reveal", [(0, 0.8, "F5", 0.8), (0.16, 0.8, "A5", 0.8),
                    (0.32, 0.9, "Bb5", 0.8), (0.52, 1, "C6", 1.5)], 0.5)
    down = ["C6", "Bb5", "A5", "G5", "F5"]
    tune("round", [(i * 0.13, 1 - i * 0.08, n, 0.6 if i < 4 else 1.4)
                   for i, n in enumerate(down)], 0.5)
    tune("lose", [(0, 1, "A5", 0.9), (0.32, 0.9, "G5", 0.9),
                  (0.64, 0.9, "F5", 0.9), (1.05, 1, "E5", 1.8)], 0.5)
    run = [(i * 0.1, 0.7 + i * 0.06, n, 0.7 if i < 4 else 1.6)
           for i, n in enumerate(["F5", "G5", "A5", "Bb5", "C6"])]
    crowd = load(str(SOURCE / "crowd.mp3"))[0][at(0.35):at(4.8)]
    crowd = fade(crowd / abs(crowd).max(), 0.1, 2.0)
    save("win", mix([(0, 1, crowd)] + [(t, v * 0.6, note(n, length))
                                       for t, v, n, length in run]), 0.75)


if __name__ == "__main__":
    TARGET.mkdir(exist_ok=True)
    cards()
    kanun()

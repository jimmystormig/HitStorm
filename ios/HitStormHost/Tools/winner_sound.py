"""Makes Resources/winner.m4a: a drum roll, and from 3.2 s a fanfare with applause.

Needs numpy and ffmpeg. Run it from ios/HitStormHost: python3 Tools/winner_sound.py
"""
import subprocess
import numpy as np

RATE, REVEAL, LENGTH = 44100, 3.2, 11.0  # REVEAL must match WinnerSound.swift
rng = np.random.default_rng(7)
out = np.zeros((int(LENGTH * RATE), 2))


def seconds(length):
    return np.arange(int(length * RATE)) / RATE


def band(sound, low, high):
    """Keeps the frequencies between low and high, with soft edges."""
    spectrum, f = np.fft.rfft(sound), np.fft.rfftfreq(len(sound), 1 / RATE)
    return np.fft.irfft(spectrum / (1 + (low / np.maximum(f, 1)) ** 4) / (1 + (f / high) ** 4), len(sound))


def add(sound, at, level, pan=0.0):
    start = int(at * RATE)
    end = min(start + len(sound), len(out))
    for side, gain in enumerate((np.sqrt((1 - pan) / 2), np.sqrt((1 + pan) / 2))):
        out[start:end, side] += sound[:end - start] * level * gain * 1.414


def snare():
    t = seconds(0.16)
    return band(rng.normal(size=len(t)), 900, 7000) * np.exp(-t * 32) + 0.5 * np.sin(2 * np.pi * 190 * t) * np.exp(-t * 45)


def timpani(pitch, length=1.6):
    t = seconds(length)
    return sum(np.sin(2 * np.pi * pitch * r * t) * np.exp(-t * d) / (i + 1) for i, (r, d) in enumerate([(1, 3), (1.5, 4.5), (1.99, 6)]))


def brass(pitch, length):
    """A few slightly detuned players, brighter at the attack."""
    t = seconds(length + (0.25 if length < 1 else 1))
    sound = np.zeros_like(t)
    envelope = np.minimum(t / 0.03, 1) * np.where(t < length, 0.75 + 0.25 * np.exp(-t * 6), np.exp(-(t - length) * (18 if length < 1 else 5)))
    for detune in (-0.004, 0.0, 0.0045):
        phase = 2 * np.pi * pitch * (1 + detune) * t + 0.12 * np.sin(2 * np.pi * 5.3 * t) * np.minimum(t, 1)
        for n in range(1, 13):
            if n * pitch < 12000:
                sound += np.sin(n * phase) / n * np.exp(-n * (0.10 + 0.10 * np.minimum(t * 3, 1)))
    return sound * envelope


# The roll gets louder and faster, and stops just before the reveal.
at = 0.0
while at < REVEAL - 0.12:
    part = at / REVEAL
    add(snare(), at, (0.25 + 0.85 * part ** 1.6) * rng.uniform(0.8, 1.1), rng.uniform(-0.25, 0.25))
    at += (0.062 - 0.018 * part) * rng.uniform(0.94, 1.06)
for beat in np.arange(0, REVEAL - 0.2, 0.4):
    add(timpani(65.4, 0.9), beat, 0.16 + 0.30 * beat / REVEAL)

# The hit.
t = seconds(3.5)
for pan in (-0.6, 0.6):
    add(band(rng.normal(size=len(t)), 3000, 14000) * np.exp(-t * 1.6), REVEAL, 0.30, pan)
add(timpani(65.4), REVEAL, 0.9)

# Ta-da-da-daa, da-daaa!
C, E, G = 261.63, 329.63, 392.00
F, A = 349.23, 440.00
for start, length, chord in [(0, 0.22, (C, E, G)), (0.30, 0.10, (C, E, G)), (0.45, 0.10, (C, E, G)), (0.60, 0.50, (C, E, G, 2 * C)),
                             (1.20, 0.28, (F, A, 2 * C)), (1.55, 0.28, (G, 493.88, 587.33)), (1.90, 2.6, (C, E, G, 2 * C, 2 * E))]:
    for i, pitch in enumerate(chord):
        add(brass(pitch, length), REVEAL + start, 0.13, (i / (len(chord) - 1) - 0.5) * 0.8)
    add(brass(chord[0] / 2, length), REVEAL + start, 0.17)
for start in (0.60, 1.20, 1.55, 1.90):
    add(timpani({1.20: 87.3, 1.55: 98.0}.get(start, 65.4)), REVEAL + start, 0.5)
add(band(rng.normal(size=len(t)), 3500, 14000) * np.exp(-t * 1.3), REVEAL + 1.90, 0.28)

# Bells that climb over the last chord.
for i, pitch in enumerate([1046.5, 1318.5, 1568.0, 2093.0, 2637.0, 3136.0]):
    t = seconds(1.6)
    add(np.sin(2 * np.pi * pitch * t) * np.exp(-t * 4) + 0.3 * np.sin(2 * np.pi * pitch * 2.76 * t) * np.exp(-t * 9),
        REVEAL + 1.95 + i * 0.09, 0.09, 0.8 * (-1) ** i)

# Applause: many single claps that thin out.
for _ in range(2600):
    at = REVEAL + 0.25 + 7.0 * rng.beta(1.3, 1.9)
    t = seconds(0.03)
    pitch = rng.uniform(900, 2300)
    clap = band(rng.normal(size=len(t)), pitch * 0.7, pitch * 1.5) * np.exp(-t * 170)
    add(clap, at, 1.1 * rng.uniform(0.3, 1), rng.uniform(-1, 1))

# A little room, then an even level without clipping.
size = int(1.3 * RATE)
for side in range(2):
    echo = rng.normal(size=size) * np.exp(-np.arange(size) / RATE * 5)
    n = len(out) + size
    wet = np.fft.irfft(np.fft.rfft(out[:, side], n) * np.fft.rfft(echo, n), n)[:len(out)]
    out[:, side] += 0.16 * wet * np.sqrt(np.mean(out[:, side] ** 2) / np.mean(wet ** 2)) * 2
out *= np.minimum(1, (LENGTH - np.arange(len(out)) / RATE) / 1.5)[:, None]
out = np.tanh(out / np.percentile(np.abs(out), 99.7) * 0.85) * 0.9

subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", "2", "-i", "-",
                "-c:a", "aac", "-b:a", "192k", "Resources/winner.m4a"], input=out.astype("<f4").tobytes(), check=True)

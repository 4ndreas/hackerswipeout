#!/usr/bin/env python3
"""Erzeugt alle Toneffekte und Musikschleifen des Spiels rein synthetisch.

Keine Samples, keine Downloads: jede Datei entsteht aus dem Code in dieser Datei
(numpy + scipy), die Musik wird am Ende mit ffmpeg nach OGG Vorbis kodiert.

Aufruf:
    python3 tools/audio/gen_audio.py              alles erzeugen und prüfen
    python3 tools/audio/gen_audio.py --only laser nur einen Klang (mehrfach möglich)
    python3 tools/audio/gen_audio.py --check      nur die vorhandenen Dateien prüfen
    python3 tools/audio/gen_audio.py --out DIR    in ein anderes Verzeichnis schreiben

Der Lauf ist deterministisch: jeder Klang hat einen eigenen, festen Zufallsstartwert.
"""
import argparse
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import wave
import zlib

import numpy as np
from scipy import signal

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.normpath(os.path.join(HERE, "..", "..", "game", "assets", "audio"))
SR = 32000    # Abtastrate der Effekte (bewusst etwas lo-fi)
SRM = 44100   # Abtastrate der Musik
SEED = 1995
FFMPEG = shutil.which("ffmpeg") or "/usr/local/bin/ffmpeg"
# smpl-Block: Schleifenende = Anzahl der Abtastwerte minus diesem Wert. Nach WAV-Norm wäre 1
# richtig (Ende einschließlich). Godot 4.7 übernimmt die Zahl aber unverändert als loop_end und
# behandelt sie als ausschließend. Mit 1 fiele je Durchlauf der letzte Abtastwert weg, deshalb 0.
LOOP_END_OFFSET = 0


# ---------------------------------------------------------------------------
# Grundbausteine
# ---------------------------------------------------------------------------

def rng_for(name):
    """Eigener Zufallsgenerator je Klang, damit --only dasselbe liefert wie ein Gesamtlauf."""
    return np.random.default_rng(SEED + zlib.crc32(name.encode()))


def db(x):
    return 20.0 * np.log10(max(float(x), 1e-12))


def lin(d):
    return 10.0 ** (d / 20.0)


def nsamp(dur, sr=SR):
    return int(round(dur * sr))


def tvec(dur, sr=SR):
    return np.arange(nsamp(dur, sr)) / sr


def expseg(n, a, b):
    """Exponentieller Verlauf von a nach b über n Abtastwerte."""
    return a * (b / a) ** np.linspace(0.0, 1.0, n)


def mtof(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def sine(f, n, sr=SR, ph=0.0):
    f = np.broadcast_to(np.asarray(f, dtype=float), (n,))
    return np.sin(2 * np.pi * (ph + np.cumsum(f) / sr - f / sr))


def saw(f, n, sr=SR, ph=0.0):
    """Sägezahn mit PolyBLEP gegen Aliasing."""
    f = np.broadcast_to(np.asarray(f, dtype=float), (n,))
    dt = f / sr
    p = (ph + np.cumsum(dt) - dt) % 1.0
    y = 2.0 * p - 1.0
    m = p < dt
    q = p[m] / dt[m]
    y[m] -= q + q - q * q - 1.0
    m = p > 1.0 - dt
    q = (p[m] - 1.0) / dt[m]
    y[m] -= q * q + q + q + 1.0
    return y


def pulse(f, n, sr=SR, duty=0.5):
    """Rechteck/Puls als Differenz zweier Sägezähne (mittelwertfrei)."""
    return 0.5 * (saw(f, n, sr) - saw(f, n, sr, ph=duty))


def lp(x, fc, sr=SR, order=4):
    return signal.sosfilt(signal.butter(order, fc, "low", fs=sr, output="sos"), x, axis=0)


def hp(x, fc, sr=SR, order=2):
    return signal.sosfilt(signal.butter(order, fc, "high", fs=sr, output="sos"), x, axis=0)


def bp(x, f1, f2, sr=SR, order=2):
    return signal.sosfilt(signal.butter(order, [f1, f2], "band", fs=sr, output="sos"), x, axis=0)


def svf(x, fc, q=0.707, mode="lp", sr=SR):
    """Zeitvariables Zustandsvariablenfilter (TPT-Form), für Filterfahrten.
    fc darf ein Verlauf sein. Schleife in reinem Python, daher nur für kurze Signale."""
    n = len(x)
    fc = np.clip(np.broadcast_to(np.asarray(fc, dtype=float), (n,)), 20.0, sr * 0.45)
    g = np.tan(np.pi * fc / sr)
    k = 1.0 / q
    a1 = 1.0 / (1.0 + g * (g + k))
    a2 = g * a1
    a3 = g * a2
    xl, a1l, a2l, a3l = x.tolist(), a1.tolist(), a2.tolist(), a3.tolist()
    out = [0.0] * n
    ic1 = ic2 = 0.0
    band = mode == "bp"
    for i in range(n):
        v3 = xl[i] - ic2
        v1 = a1l[i] * ic1 + a2l[i] * v3
        v2 = ic2 + a2l[i] * ic1 + a3l[i] * v3
        ic1 = 2.0 * v1 - ic1
        ic2 = 2.0 * v2 - ic2
        out[i] = v1 if band else v2
    return np.array(out)


def fade(x, t_in=0.0005, t_out=0.01, sr=SR):
    x = x.copy()
    a = min(nsamp(t_in, sr), len(x) // 2)
    b = min(nsamp(t_out, sr), len(x) // 2)
    if a > 0:
        r = 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, a))
        x[:a] = (x[:a].T * r).T
    if b > 0:
        r = 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, b))
        x[-b:] = (x[-b:].T * r).T
    return x


def ar(n, attack, tau, sr=SR):
    """Hüllkurve: kurzer linearer Anstieg, danach exponentieller Abfall."""
    t = np.arange(n) / sr
    return np.minimum(1.0, t / max(attack, 1e-6)) * np.exp(-t / tau)


def place(buf, pos, sig, gain=1.0):
    """Mischt sig ab Position pos (Abtastwerte) in buf, schneidet am Ende ab."""
    pos = int(pos)
    if pos >= len(buf):
        return
    m = min(len(sig), len(buf) - pos)
    buf[pos:pos + m] += gain * sig[:m]


def norm(x, peak_db):
    return x * (lin(peak_db) / max(np.max(np.abs(x)), 1e-9))


def finish(x, dur, peak_db, t_out=0.01):
    """Abschluss eines Effekts: Länge, Rumpel- und Höhenfilter, Blenden, Pegel."""
    n = nsamp(dur)
    y = np.zeros(n)
    m = min(n, len(x))
    y[:m] = x[:m]
    y = hp(y, 22.0)             # kein Gleichanteil, kein Infraschall
    y = lp(y, 9000.0, order=6)  # nichts Scharfes oberhalb von etwa 9 kHz
    y -= np.mean(y)
    y = fade(y, 0.0005, t_out)
    return norm(y, peak_db)


def periodic_noise(n, sr, f_lo, f_hi, rng, tilt=0.0):
    """Exakt periodisches Bandrauschen (über FFT gebaut): Ende geht nahtlos in den Anfang."""
    freqs = np.fft.rfftfreq(n, 1.0 / sr)
    mag = np.zeros_like(freqs)
    m = (freqs >= f_lo) & (freqs <= f_hi)
    mag[m] = (freqs[m] / f_lo) ** tilt
    # weiche Bandkanten
    edge = np.clip((freqs - f_lo) / (0.3 * f_lo), 0, 1) * np.clip((f_hi - freqs) / (0.3 * f_hi), 0, 1)
    spec = mag * edge * np.exp(1j * rng.uniform(0, 2 * np.pi, len(freqs)))
    y = np.fft.irfft(spec, n)
    return y / np.max(np.abs(y))


# ---------------------------------------------------------------------------
# Effekte (mono, 32 kHz)
# ---------------------------------------------------------------------------

def fx_laser(rng):
    n = nsamp(0.15)
    t = np.arange(n) / SR
    f = 430.0 + 2300.0 * np.exp(-t / 0.032)
    s = pulse(f, n, duty=0.3) + 0.35 * sine(f * 0.5, n)
    s *= ar(n, 0.0015, 0.042)
    click = hp(rng.standard_normal(n), 3000.0) * np.exp(-t / 0.002) * 0.25
    return finish(lp(s + click, 6000.0), 0.15, -6.0, 0.02)


def fx_rocket(rng):
    n = nsamp(0.7)
    t = np.arange(n) / SR
    thump = sine(45.0 + 95.0 * np.exp(-t / 0.05), n) * ar(n, 0.002, 0.1)
    whoosh = svf(rng.standard_normal(n), expseg(n, 450.0, 3200.0), q=1.3, mode="bp")
    whoosh *= (1.0 - np.exp(-t / 0.03)) * np.exp(-t / 0.2)
    rumble = lp(rng.standard_normal(n), 380.0) * np.exp(-t / 0.28)
    return finish(1.0 * thump + 0.9 * whoosh + 0.5 * rumble, 0.7, -4.0, 0.08)


def fx_empty(rng):
    n = nsamp(0.07)
    t = np.arange(n) / SR
    x = bp(rng.standard_normal(n), 1500.0, 5000.0) * np.exp(-t / 0.0015)
    x += 0.7 * sine(900.0, n) * np.exp(-t / 0.005)
    clack = np.zeros(n)
    d = nsamp(0.024)
    m = n - d
    clack[d:] = sine(560.0, m) * np.exp(-np.arange(m) / SR / 0.007) * 0.6
    return finish(x + clack, 0.07, -12.0, 0.01)


def _blip(f, dur, tau=None):
    n = nsamp(dur)
    s = sine(f, n) + 0.25 * pulse(f, n)
    if tau:
        s *= np.exp(-np.arange(n) / SR / tau)
    return fade(s, 0.002, 0.008)


def fx_lock(rng):
    x = np.zeros(nsamp(0.17))
    place(x, 0, _blip(1568.0, 0.055))
    place(x, nsamp(0.085), _blip(2093.0, 0.075))
    return finish(x, 0.17, -11.0, 0.008)


def _metal(n, freqs, amps, taus, sr=SR):
    t = np.arange(n) / sr
    y = np.zeros(n)
    for f, a, tau in zip(freqs, amps, taus):
        y += a * np.sin(2 * np.pi * f * t) * np.exp(-t / tau)
    return y


def fx_hit(rng):
    n = nsamp(0.15)
    t = np.arange(n) / SR
    ratios = np.array([1.0, 2.32, 3.87, 5.19, 6.71])
    x = _metal(n, 1100.0 * ratios, [1.0, 0.7, 0.5, 0.35, 0.2], 0.035 / np.sqrt(ratios))
    x += 0.6 * bp(rng.standard_normal(n), 2000.0, 7000.0) * np.exp(-t / 0.003)
    return finish(x, 0.15, -8.0, 0.02)


def fx_explosion(rng):
    n = nsamp(0.9)
    t = np.arange(n) / SR
    body = svf(rng.standard_normal(n), expseg(n, 7000.0, 180.0), q=0.9) * ar(n, 0.002, 0.22)
    thump = sine(38.0 + 85.0 * np.exp(-t / 0.06), n) * ar(n, 0.003, 0.18)
    crack = hp(rng.standard_normal(n), 2500.0) * np.exp(-t / 0.006) * 0.5
    x = np.tanh(1.6 * (0.9 * body / np.max(np.abs(body)) + 0.9 * thump + crack))
    return finish(x, 0.9, -3.0, 0.12)


def fx_explosion_big(rng):
    n = nsamp(2.0)
    t = np.arange(n) / SR
    body = svf(rng.standard_normal(n), expseg(n, 6000.0, 100.0), q=0.8) * ar(n, 0.003, 0.5)
    body /= np.max(np.abs(body))
    thump = sine(30.0 + 70.0 * np.exp(-t / 0.1), n) * ar(n, 0.004, 0.45)
    grollen = lp(rng.standard_normal(n), 240.0)
    grollen *= (0.4 + np.abs(lp(rng.standard_normal(n), 11.0))) * np.exp(-t / 0.8)
    grollen /= np.max(np.abs(grollen))
    x = 0.9 * body + 1.0 * thump + 0.6 * grollen
    # Nachexplosionen
    for delay, g in ((0.19, 0.55), (0.43, 0.4), (0.74, 0.25)):
        m = nsamp(0.6)
        tb = np.arange(m) / SR
        b = lp(rng.standard_normal(m), 2400.0) * ar(m, 0.004, 0.14)
        b += 1.5 * sine(40.0 + 60.0 * np.exp(-tb / 0.05), m) * ar(m, 0.004, 0.15)
        place(x, nsamp(delay), b / np.max(np.abs(b)), g)
    x += hp(rng.standard_normal(n), 2500.0) * np.exp(-t / 0.008) * 0.5
    return finish(np.tanh(2.0 * x), 2.0, -3.0, 0.3)


def fx_enemy_shot(rng):
    n = nsamp(0.3)
    t = np.arange(n) / SR
    f = 140.0 + 620.0 * np.exp(-t / 0.07)
    s = saw(f, n) * (1.0 + 0.5 * np.sin(2 * np.pi * 45.0 * t)) + 0.5 * pulse(f * 0.5, n)
    s *= ar(n, 0.003, 0.1)
    return finish(lp(s, 3200.0), 0.3, -6.0, 0.04)


def fx_player_hit(rng):
    n = nsamp(0.4)
    t = np.arange(n) / SR
    buzz = 0.6 * pulse(88.0, n) + 0.4 * saw(133.0, n)
    buzz *= 0.6 + 0.4 * np.sign(np.sin(2 * np.pi * 31.0 * t))
    buzz += 0.2 * rng.standard_normal(n)
    buzz = np.tanh(3.0 * bp(buzz, 150.0, 2800.0)) * ar(n, 0.002, 0.13)
    thud = sine(50.0 + 95.0 * np.exp(-t / 0.04), n) * ar(n, 0.002, 0.1)
    return finish(0.8 * buzz + 1.0 * thud, 0.4, -4.0, 0.05)


def fx_wall_hit(rng):
    n = nsamp(0.3)
    t = np.arange(n) / SR
    bang = lp(rng.standard_normal(n), 3500.0) * np.exp(-t / 0.02)
    bang /= np.max(np.abs(bang))
    metal = _metal(n, [430.0, 977.0, 1513.0, 2290.0, 3120.0], [1.0, 0.8, 0.6, 0.4, 0.3],
                   [0.07, 0.06, 0.05, 0.04, 0.03])
    scrape = bp(rng.standard_normal(n), 1800.0, 4500.0)
    rough = np.abs(lp(rng.standard_normal(n), 60.0))
    scrape *= (0.3 + rough / np.max(rough)) * np.minimum(1.0, t / 0.02) * np.exp(-t / 0.1)
    scrape /= np.max(np.abs(scrape))
    return finish(1.0 * bang + 0.4 * metal + 0.55 * scrape, 0.3, -5.0, 0.04)


def fx_crash(rng):
    n = nsamp(0.6)
    t = np.arange(n) / SR
    thump = sine(35.0 + 115.0 * np.exp(-t / 0.05), n) * ar(n, 0.002, 0.16)
    body = svf(rng.standard_normal(n), expseg(n, 5000.0, 250.0), q=0.9) * ar(n, 0.002, 0.14)
    body /= np.max(np.abs(body))
    metal = _metal(n, [173.0, 281.0, 447.0, 713.0, 1130.0], [1.0, 0.8, 0.6, 0.45, 0.3],
                   [0.22, 0.2, 0.16, 0.12, 0.09])
    x = np.tanh(2.0 * (1.0 * thump + 0.9 * body + 0.2 * metal))
    return finish(x, 0.6, -3.0, 0.1)


def fx_alarm(rng):
    seg = nsamp(0.3)
    x = np.zeros(nsamp(1.2))
    for i in range(4):
        f = 660.0 if i % 2 == 0 else 495.0
        s = 0.6 * saw(f, seg) + 0.4 * pulse(f, seg) + 0.3 * sine(f * 0.5, seg)
        place(x, i * seg, fade(s, 0.008, 0.012))
    return finish(lp(x, 2800.0), 1.2, -10.0, 0.012)


def _chip(f, dur, tau, duty=0.25, cutoff=4500.0, vib=0.0):
    """Einfache Jingle-Stimme: Puls mit Tiefpass und abklingender Hüllkurve."""
    n = nsamp(dur)
    t = np.arange(n) / SR
    ff = f * (1.0 + vib * np.sin(2 * np.pi * 5.5 * t) * np.minimum(1.0, t / 0.3))
    s = pulse(ff, n, duty=duty) + 0.4 * sine(ff, n)
    return fade(lp(s, cutoff) * ar(n, 0.004, tau), 0.001, 0.02)


def _echo(x, delay, gain, taps=3):
    y = x.copy()
    d = nsamp(delay)
    for k in range(1, taps + 1):
        if k * d < len(x):
            y[k * d:] += gain ** k * x[:len(x) - k * d]
    return y


def fx_task_start(rng):
    x = np.zeros(nsamp(0.5))
    for i, (m, dur) in enumerate(((69, 0.11), (72, 0.11), (76, 0.3))):
        place(x, nsamp(0.1 * i), _chip(mtof(m), dur, 0.12))
    return finish(_echo(x, 0.1, 0.25, 1), 0.5, -9.0, 0.05)


def fx_task_done(rng):
    x = np.zeros(nsamp(0.9))
    for i, m in enumerate((72, 76, 79)):
        place(x, nsamp(0.09 * i), _chip(mtof(m), 0.1, 0.12))
    for m, g in ((84, 1.0), (79, 0.5), (76, 0.4)):
        place(x, nsamp(0.27), _chip(mtof(m), 0.62, 0.22), g)
    return finish(_echo(x, 0.09, 0.3, 2), 0.9, -8.0, 0.08)


def fx_gate_open(rng):
    n = nsamp(0.8)
    nf = nsamp(0.62)
    t = np.arange(nf) / SR
    f = expseg(nf, 320.0, 55.0)
    field = saw(f, nf) + 0.5 * saw(f * 1.505, nf)
    trem = 0.6 + 0.4 * np.sin(2 * np.pi * np.cumsum(expseg(nf, 40.0, 8.0)) / SR)
    field = svf(field * trem, expseg(nf, 4000.0, 300.0), q=1.5)
    field *= (1.0 - t / t[-1]) ** 0.8
    field /= np.max(np.abs(field))
    x = np.zeros(n)
    place(x, 0, field, 0.7)
    m = n - nsamp(0.58)
    tc = np.arange(m) / SR
    clunk = sine(60.0 + 80.0 * np.exp(-tc / 0.02), m) * np.exp(-tc / 0.05)
    clunk += 0.5 * _metal(m, [310.0, 820.0, 1370.0], [1.0, 0.6, 0.4], [0.05, 0.035, 0.025])
    clunk += 0.4 * lp(rng.standard_normal(m), 3000.0) * np.exp(-tc / 0.004)
    place(x, nsamp(0.58), clunk, 1.0)
    return finish(x, 0.8, -6.0, 0.04)


def fx_respawn(rng):
    n = nsamp(0.7)
    t = np.arange(n) / SR
    f = expseg(n, 180.0, 1800.0)
    s = sine(f, n) + 0.5 * sine(1.5 * f, n) + 0.25 * saw(2.0 * f, n)
    shimmer = svf(rng.standard_normal(n), 2.0 * f, q=4.0, mode="bp")
    env = np.sin(0.5 * np.pi * np.minimum(1.0, t / 0.55)) ** 2 * np.exp(-np.maximum(0.0, t - 0.55) / 0.04)
    x = (s + 0.5 * shimmer / np.max(np.abs(shimmer))) * env
    m = n - nsamp(0.55)
    place(x, nsamp(0.55), sine(1760.0, m) * np.exp(-np.arange(m) / SR / 0.05), 1.2)
    return finish(x, 0.7, -7.0, 0.03)


def _bass_note(f, dur, tau):
    n = nsamp(dur)
    return fade(lp(saw(f, n) + sine(f, n), 600.0) * ar(n, 0.005, tau), 0.001, 0.03)


def fx_level_done(rng):
    x = np.zeros(nsamp(2.3))
    # Kadenz F, G, A-Dur: jeweils ein schnelles Arpeggio, der Schlussakkord klingt aus
    for k, (notes, bass) in enumerate((((65, 69, 72, 77), 41), ((67, 71, 74, 79), 43))):
        for i, m in enumerate(notes):
            place(x, nsamp(0.4 * k + 0.1 * i), _chip(mtof(m), 0.12, 0.1))
        place(x, nsamp(0.4 * k), _bass_note(mtof(bass), 0.4, 0.3), 0.8)
    for i, m in enumerate((69, 73, 76, 81)):
        place(x, nsamp(0.8 + 0.05 * i), _chip(mtof(m), 1.45 - 0.05 * i, 0.5, vib=0.004), 0.75)
    place(x, nsamp(0.8), _bass_note(mtof(45), 1.45, 0.6), 0.9)
    return finish(_echo(x, 0.15, 0.25, 2), 2.3, -7.0, 0.25)


def fx_game_over(rng):
    x = np.zeros(nsamp(2.4))
    for i, m in enumerate((76, 74, 72, 71)):
        place(x, nsamp(0.3 * i), _chip(mtof(m), 0.32, 0.3, duty=0.5, cutoff=2500.0))
    for start, dur, m in ((0.0, 0.6, 45), (0.6, 0.3, 41), (0.9, 0.3, 40)):
        place(x, nsamp(start), _bass_note(mtof(m), dur + 0.03, 0.5), 0.8)
    # Schlusston sinkt am Ende leicht ab und wird dunkler
    n = nsamp(1.2)
    t = np.arange(n) / SR
    bend = 2.0 ** (-1.5 * np.clip((t - 0.6) / 0.6, 0, 1) ** 2 / 12.0)
    vib = 1.0 + 0.005 * np.sin(2 * np.pi * 5.0 * t) * np.minimum(1.0, t / 0.4)
    last = pulse(mtof(69) * bend * vib, n) + 0.7 * saw(mtof(45) * bend, n) + sine(mtof(45) * bend, n)
    last = svf(last, expseg(n, 2600.0, 350.0), q=1.0) * ar(n, 0.005, 0.7)
    place(x, nsamp(1.2), last / np.max(np.abs(last)), 1.3)
    return finish(_echo(x, 0.3, 0.2, 1), 2.4, -7.0, 0.3)


def fx_ui_move(rng):
    n = nsamp(0.03)
    return finish(sine(2000.0, n) * np.exp(-np.arange(n) / SR / 0.006), 0.03, -16.0, 0.005)


def fx_ui_ok(rng):
    x = np.zeros(nsamp(0.1))
    place(x, 0, _blip(1320.0, 0.04))
    place(x, nsamp(0.04), _blip(1980.0, 0.06, tau=0.03))
    return finish(x, 0.1, -14.0, 0.01)


def fx_score_fall(rng):
    n = nsamp(0.6)
    t = np.arange(n) / SR
    f = expseg(n, 2400.0, 600.0) * (1.0 + 0.01 * np.sin(2 * np.pi * 12.0 * t))
    whistle = sine(f, n)
    air = svf(rng.standard_normal(n), f, q=6.0, mode="bp")
    wind = lp(rng.standard_normal(n), 1200.0)
    x = whistle + 0.6 * air / np.max(np.abs(air)) + 0.5 * wind / np.max(np.abs(wind))
    x *= 0.08 + (t / t[-1]) ** 1.5
    return finish(x, 0.6, -8.0, 0.008)


def fx_score_slam(rng):
    n = nsamp(1.0)
    t = np.arange(n) / SR
    thump = sine(28.0 + 95.0 * np.exp(-t / 0.05), n) * ar(n, 0.002, 0.25)
    body = svf(rng.standard_normal(n), expseg(n, 3500.0, 150.0), q=0.9) * ar(n, 0.002, 0.12)
    body /= np.max(np.abs(body))
    crack = bp(rng.standard_normal(n), 500.0, 2500.0) * np.exp(-t / 0.004)
    x = 1.0 * thump + 0.9 * body + 0.5 * crack
    # Geröll: viele kleine Körner, anfangs dicht, dann seltener und leiser
    for _ in range(28):
        u = rng.uniform()
        start = 0.07 + 0.75 * u ** 1.6
        m = nsamp(rng.uniform(0.008, 0.03))
        fc = rng.uniform(300.0, 1800.0)
        g = bp(rng.standard_normal(m + 64), fc * 0.7, fc * 1.4)[64:] * np.exp(-np.arange(m) / SR / 0.006)
        place(x, nsamp(start), g / np.max(np.abs(g)), 0.3 * (1.0 - 0.7 * u) * rng.uniform(0.5, 1.0))
    return finish(np.tanh(1.8 * x), 1.0, -3.0, 0.15)


def fx_letters_scatter(rng):
    n = nsamp(1.2)
    x = np.zeros(n)
    times = np.sort(np.concatenate(([0.0, 0.012, 0.03], 1.02 * rng.uniform(size=21) ** 1.4)))
    for ti in times:
        m = nsamp(0.12)
        t = np.arange(m) / SR
        f = rng.uniform(350.0, 1600.0)
        tau = rng.uniform(0.012, 0.035)
        k = np.sin(2 * np.pi * f * t) * np.exp(-t / tau)
        k += 0.5 * np.sin(2 * np.pi * f * rng.uniform(2.1, 2.9) * t) * np.exp(-t / (tau * 0.6))
        k += 0.5 * lp(rng.standard_normal(m), 4000.0) * np.exp(-t / 0.002)
        place(x, nsamp(ti), k, rng.uniform(0.45, 1.0) * (1.0 - 0.55 * ti / 1.02))
    return finish(x, 1.2, -6.0, 0.05)


def fx_engine(rng):
    """Antrieb: nahtlose 2-s-Schleife. Alle Teiltöne haben eine ganze Zahl von Perioden
    in 2 s (Vielfache von 0,5 Hz), das Rauschen ist per FFT periodisch gebaut.
    Deshalb keine Blenden und kein nachträgliches Filter (beides würde die Naht stören)."""
    n = nsamp(2.0)
    t = np.arange(n) / SR
    f0 = 62.0
    x = np.zeros(n)
    amps = [1.0, 0.6, 0.34, 0.22, 0.12, 0.07, 0.04]
    for h, a in enumerate(amps, start=1):
        ph = rng.uniform(0, 2 * np.pi)
        x += a * np.sin(2 * np.pi * f0 * h * t + ph)
        # leicht verstimmter Partner: langsame Schwebung, die genau in die Schleife passt
        det = 0.5 if h % 2 else 1.0
        x += 0.35 * a * np.sin(2 * np.pi * (f0 * h + det) * t + rng.uniform(0, 2 * np.pi))
    # hohes Antigrav-Singen, sehr leise
    x += 0.035 * np.sin(2 * np.pi * 496.0 * t) + 0.03 * np.sin(2 * np.pi * 497.5 * t + 1.0)
    x += 0.015 * np.sin(2 * np.pi * 744.0 * t + 2.0)
    x *= 1.0 + 0.06 * np.sin(2 * np.pi * 6.5 * t)
    air = periodic_noise(n, SR, 150.0, 2500.0, rng, tilt=-1.0)
    x += 0.22 * air * (1.0 + 0.3 * np.sin(2 * np.pi * 3.0 * t))
    x -= np.mean(x)
    return norm(x, -9.0)


EFFECTS = {
    "laser": fx_laser, "rocket": fx_rocket, "empty": fx_empty, "lock": fx_lock, "hit": fx_hit,
    "explosion": fx_explosion, "explosion_big": fx_explosion_big, "enemy_shot": fx_enemy_shot,
    "player_hit": fx_player_hit, "wall_hit": fx_wall_hit, "crash": fx_crash, "alarm": fx_alarm,
    "task_start": fx_task_start, "task_done": fx_task_done, "gate_open": fx_gate_open,
    "respawn": fx_respawn, "level_done": fx_level_done, "game_over": fx_game_over,
    "ui_move": fx_ui_move, "ui_ok": fx_ui_ok, "score_fall": fx_score_fall,
    "score_slam": fx_score_slam, "letters_scatter": fx_letters_scatter, "engine": fx_engine,
}


# ---------------------------------------------------------------------------
# Musik: Stimmen (44,1 kHz)
# ---------------------------------------------------------------------------

def v_kick(soft=False):
    n = nsamp(0.34, SRM)
    t = np.arange(n) / SRM
    f = 47.0 + (60.0 if soft else 115.0) * np.exp(-t / 0.028)
    s = sine(f, n, SRM) * ar(n, 0.001, 0.2 if soft else 0.16, SRM)
    if not soft:
        s = np.tanh(1.8 * s)
    return fade(s, 0.0003, 0.03, SRM)


def v_snare(rng):
    n = nsamp(0.24, SRM)
    t = np.arange(n) / SRM
    tone = sine(180.0 + 80.0 * np.exp(-t / 0.02), n, SRM) * np.exp(-t / 0.06)
    nz = bp(rng.standard_normal(n), 1400.0, 7000.0, SRM) * np.exp(-t / 0.085)
    s = 0.7 * tone + 0.9 * nz / np.max(np.abs(nz))
    return fade(s / np.max(np.abs(s)), 0.0003, 0.03, SRM)


def v_clap(rng):
    n = nsamp(0.26, SRM)
    t = np.arange(n) / SRM
    env = np.exp(-np.maximum(0.0, t - 0.022) / 0.07) * (t >= 0.022)
    for d in (0.0, 0.009, 0.016):
        env += 0.7 * np.exp(-np.maximum(0.0, t - d) / 0.004) * (t >= d)
    s = bp(rng.standard_normal(n), 900.0, 3600.0, SRM) * env
    return fade(s / np.max(np.abs(s)), 0.0003, 0.03, SRM)


def v_hat(rng, open_=False):
    n = nsamp(0.3 if open_ else 0.08, SRM)
    t = np.arange(n) / SRM
    s = lp(hp(rng.standard_normal(n), 6500.0, SRM, 4), 10500.0, SRM) * np.exp(-t / (0.085 if open_ else 0.018))
    return fade(s / np.max(np.abs(s)), 0.0003, 0.02, SRM)


def v_crash(rng):
    n = nsamp(2.6, SRM)
    t = np.arange(n) / SRM
    s = lp(hp(rng.standard_normal(n), 3000.0, SRM, 2), 9500.0, SRM) * np.exp(-t / 0.7)
    return fade(s / np.max(np.abs(s)), 0.001, 0.3, SRM)


def v_acid(midi, n_gate, cutoff, env_amt=2.5, q=5.0, accent=False):
    """Acid-Basston: Sägezahn durch resonantes Tiefpassfilter mit eigener Filterhüllkurve."""
    f = mtof(midi)
    rel = nsamp(0.02, SRM)
    n = n_gate + rel
    t = np.arange(n) / SRM
    s = saw(f, n, SRM) + 0.3 * pulse(f * 0.5, n, SRM)
    amt = env_amt * (1.6 if accent else 1.0)
    fc = cutoff * (1.0 + amt * np.exp(-t / (0.11 if accent else 0.07)))
    y = svf(s, fc, q=q * (1.3 if accent else 1.0), sr=SRM)
    env = np.minimum(1.0, t / 0.003) * np.exp(-t / 0.35)
    env[n_gate:] *= np.linspace(1.0, 0.0, rel)
    return np.tanh(1.5 * y * env) * (1.25 if accent else 1.0)


def v_stab(midis, n):
    """Kurzer verstimmter Sägezahn-Akkord."""
    rel = nsamp(0.05, SRM)
    m = n + rel
    t = np.arange(m) / SRM
    s = np.zeros(m)
    for i, mi in enumerate(midis):
        f = mtof(mi) * (1.0 + 0.03 * np.exp(-t / 0.02))  # kurzer Tonhöhen-Zupfer nach unten
        for k, det in enumerate((0.994, 1.0, 1.007)):
            s += saw(f * det, m, SRM, ph=(0.13 * i + 0.31 * k) % 1.0)
    s = lp(s, 2400.0, SRM)
    env = np.minimum(1.0, t / 0.004) * np.exp(-t / 0.12)
    env[n:] *= np.linspace(1.0, 0.0, rel)
    s *= env
    return s / np.max(np.abs(s))


def v_lead(midi, n, cutoff=2800.0, bright=1.0):
    rel = nsamp(0.06, SRM)
    m = n + rel
    t = np.arange(m) / SRM
    f = mtof(midi) * (1.0 + 0.004 * np.sin(2 * np.pi * 5.5 * t) * np.minimum(1.0, t / 0.25))
    s = saw(f * 0.996, m, SRM) + saw(f * 1.004, m, SRM, ph=0.4) + 0.6 * pulse(f * 0.5, m, SRM)
    s = lp(s, cutoff * bright, SRM)
    env = np.minimum(1.0, t / 0.006) * (0.6 + 0.4 * np.exp(-t / 0.08))
    env[n:] *= np.linspace(1.0, 0.0, rel)
    return s * env / 2.6


def v_pad(midis, n, cutoff, attack=0.5, release=0.8):
    """Flächenklang in Stereo: links und rechts leicht unterschiedlich verstimmt."""
    rel = nsamp(release, SRM)
    m = n + rel
    t = np.arange(m) / SRM
    out = np.zeros((m, 2))
    for ch, dets in enumerate(((0.993, 1.004), (0.997, 1.008))):
        for i, mi in enumerate(midis):
            for k, det in enumerate(dets):
                out[:, ch] += saw(mtof(mi) * det, m, SRM, ph=(0.17 * i + 0.37 * k + 0.23 * ch) % 1.0)
    out = lp(out, cutoff, SRM)
    env = np.minimum(1.0, t / attack) ** 1.5
    env[n:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, rel))
    out *= env[:, None]
    return out / (2.0 * len(midis))


def v_pluck(midi, n, cutoff=500.0, tau=0.18):
    rel = nsamp(0.03, SRM)
    m = n + rel
    t = np.arange(m) / SRM
    f = mtof(midi)
    s = saw(f, m, SRM) + 0.8 * sine(f, m, SRM)
    s = lp(s, cutoff, SRM, order=2)
    env = np.minimum(1.0, t / 0.004) * np.exp(-t / tau)
    env[n:] *= np.linspace(1.0, 0.0, rel)
    return s * env / 1.6


def v_bell(midi, dur=1.6):
    n = nsamp(dur, SRM)
    t = np.arange(n) / SRM
    f = mtof(midi)
    s = np.sin(2 * np.pi * f * t) * np.exp(-t / 0.5)
    s += 0.35 * np.sin(2 * np.pi * 2.0 * f * t) * np.exp(-t / 0.25)
    s += 0.2 * np.sin(2 * np.pi * 3.01 * f * t) * np.exp(-t / 0.12)
    return fade(s, 0.003, 0.2, SRM)


# ---------------------------------------------------------------------------
# Musik: winziger Schrittsequenzer
# ---------------------------------------------------------------------------

class Song:
    """Raster aus Takten zu je 16 Schritten (Sechzehntel). Jede Spur ist ein Stereopuffer,
    der länger ist als die Schleife: was über das Ende hinausklingt (Ausklang, Echo, Hall),
    wird am Schluss auf den Anfang zurückgefaltet. So schließt die Schleife ohne Naht."""

    def __init__(self, bpm, bars, tail_s=8.0):
        step = SRM * 60.0 / bpm / 4.0
        assert abs(step - round(step)) < 1e-9, "Tempo muss ganze Abtastwerte je Schritt ergeben"
        self.bpm = bpm
        self.bars = bars
        self.step = int(round(step))
        self.bar = 16 * self.step
        self.length = bars * self.bar
        self.total = self.length + nsamp(tail_s, SRM)
        self.buses = {}

    def bus(self, name):
        if name not in self.buses:
            self.buses[name] = np.zeros((self.total, 2))
        return self.buses[name]

    def pos(self, bar, step=0.0):
        return int(round(bar * self.bar + step * self.step))

    def add(self, name, bar, step, sig, gain=1.0, pan=0.0):
        buf = self.bus(name)
        p = self.pos(bar, step)
        m = min(len(sig), self.total - p)
        if m <= 0:
            return
        if sig.ndim == 1:
            a = (pan + 1.0) * np.pi / 4.0
            buf[p:p + m, 0] += gain * np.cos(a) * sig[:m]
            buf[p:p + m, 1] += gain * np.sin(a) * sig[:m]
        else:
            buf[p:p + m] += gain * sig[:m]

    def pingpong(self, name, steps, feedback=0.4, wet=0.5, taps=5):
        """Echo, das zwischen links und rechts springt."""
        buf = self.bus(name)
        dry = buf.copy()
        d = steps * self.step
        for k in range(1, taps + 1):
            if k * d >= self.total:
                break
            src = dry[:self.total - k * d]
            if k % 2:
                src = src[:, ::-1]
            buf[k * d:] += wet * feedback ** (k - 1) * src

    def reverb(self, name, rng, wet=0.25, decay=0.5, length=2.0):
        """Schlichter Hall: Faltung mit abklingendem, gefiltertem Rauschen."""
        buf = self.bus(name)
        n = nsamp(length, SRM)
        t = np.arange(n) / SRM
        ir = rng.standard_normal((n, 2)) * np.exp(-t / decay)[:, None]
        ir = lp(hp(ir, 300.0, SRM), 5000.0, SRM)
        ir /= np.sqrt(np.sum(ir ** 2, axis=0))
        for ch in range(2):
            buf[:, ch] += wet * signal.fftconvolve(buf[:, ch], ir[:, ch])[:self.total]

    def folded(self, name):
        buf = self.buses[name]
        out = buf[:self.length].copy()
        rest = buf[self.length:]
        while len(rest):
            chunk = rest[:self.length]
            out[:len(chunk)] += chunk
            rest = rest[self.length:]
        return out

    def duck_curve(self, kick_positions, depth=0.5, tau=0.1):
        """Periodische Absenkkurve (Sidechain): Bass und Flächen weichen der Bassdrum aus."""
        n = nsamp(0.6, SRM)
        pulse_ = np.exp(-np.arange(n) / SRM / tau)
        env = np.zeros(self.length)
        for p in kick_positions:
            idx = (p + np.arange(n)) % self.length
            env[idx] = np.maximum(env[idx], pulse_)
        return (1.0 - depth * env)[:, None]

    def master(self, gains, duck=None, ducked=(), drive=1.3, peak_db=-1.5):
        mix = np.zeros((self.length, 2))
        for name, g in gains.items():
            if name not in self.buses:
                continue
            b = self.folded(name)
            if duck is not None and name in ducked:
                b = b * duck
            mix += g * b
        mix /= np.max(np.abs(mix))
        mix = np.tanh(drive * mix) / np.tanh(drive)  # sanfte Sättigung, gedächtnislos (nahtsicher)
        mix -= np.mean(mix, axis=0)
        return mix * lin(peak_db)


# Tonvorrat a-Moll (natürlich). Alles wird auf diese Töne gezogen.
A_MINOR = (0, 2, 3, 5, 7, 8, 10)


def snap(midi):
    """Zieht eine Tonhöhe auf den nächsten Ton von a-Moll (bei Gleichstand nach oben)."""
    for d in (0, 1, -1, 2, -2):
        if (midi + d - 9) % 12 in A_MINOR:
            return midi + d
    return midi


# ---------------------------------------------------------------------------
# Musik: Stücke
# ---------------------------------------------------------------------------

def music_game(rng):
    """Spielmusik: 140 BPM, 40 Takte, a-Moll. Fünf Abschnitte zu je 8 Takten:
    0 Aufbau (Filter öffnet sich), 1 Breakbeat mit Stabs, 2 volle Fahrt mit Melodie,
    3 Zwischenteil ohne Bassdrum mit Fläche und Wirbel, 4 Finale. Läuft ohne Vorspiel im Kreis."""
    s = Song(140, 40, tail_s=7.0)
    kick, snare, clap = v_kick(), v_snare(rng), v_clap(rng)
    hat, ohat, crash = v_hat(rng), v_hat(rng, True), v_crash(rng)
    kicks = []

    roots = [33, 33, 29, 31, 33, 33, 38, 28]          # A A F G A A D E
    chords = [(57, 60, 64), (57, 60, 64), (57, 60, 65), (55, 59, 62),
              (57, 60, 64), (57, 60, 64), (57, 62, 65), (55, 59, 64)]
    # Basslinien: Halbtonabstand zum Grundton je Schritt (None = Pause), Akzente getrennt
    p1 = [0, None, 0, 12, None, 0, 3, None, 0, 12, None, 0, 7, None, 10, 12]
    p2 = [0, 0, 12, 0, 3, 0, 12, 0, 0, 7, 12, 0, 10, 12, 15, 12]
    acc1 = {3, 9, 14}
    acc2 = {2, 6, 10, 14}
    stab_steps = [0, 3, 6, 10, 13]
    # Melodie: (Schritt, MIDI-Ton, Länge in Schritten)
    motif_a = [(0, 69, 2), (3, 72, 2), (6, 74, 2), (8, 76, 4), (14, 74, 2),
               (16, 72, 2), (19, 69, 2), (22, 67, 2), (24, 69, 6)]
    motif_bar = {
        2: [(0, 69, 3), (3, 72, 3), (6, 77, 2), (8, 76, 3), (11, 72, 3), (14, 69, 2)],
        3: [(0, 71, 3), (3, 74, 3), (6, 79, 2), (8, 74, 4), (12, 71, 2), (14, 67, 2)],
        6: [(0, 69, 3), (3, 74, 3), (6, 77, 2), (8, 76, 3), (11, 74, 3), (14, 69, 2)],
        7: [(0, 67, 3), (3, 71, 3), (6, 76, 2), (8, 74, 4), (12, 71, 4)],
    }

    def lead_notes(cb):
        if cb in (0, 4):
            return [n for n in motif_a if n[0] < 16]
        if cb in (1, 5):
            return [(st - 16, m, ln) for st, m, ln in motif_a if st >= 16]
        return motif_bar[cb]

    for b in range(s.bars):
        sec, cb = b // 8, b % 8
        root = roots[cb]

        # --- Schlagzeug ---
        k_steps, sn, ghost, cl = [], [], [], []
        ch = [(i, (0.55, 0.22, 0.7, 0.22)[i % 4]) for i in range(16)]
        oh = [2, 6, 10, 14]
        if sec == 0:
            k_steps = [0, 4, 8, 12]
            cl = [4, 12] if cb >= 4 else []
        elif sec == 1:
            k_steps, sn, ghost = [0, 7, 10], [4, 12], [(9, 0.3), (15, 0.35)]
            ch = [(i, 0.6 if i % 2 == 0 else 0.18) for i in range(16)]
            oh = [14]
        elif sec == 2:
            k_steps, sn, ghost = [0, 4, 8, 12], [4, 12], [(7, 0.25), (15, 0.3)]
        elif sec == 3:
            oh = []
            ch = [(i, 0.5) for i in range(0, 16, 2)] if cb >= 4 else []
            if cb == 6:
                ghost = [(i, 0.2 + 0.03 * i) for i in range(0, 16, 2)]
            if cb == 7:
                ghost = [(i, 0.4 + 0.04 * i) for i in range(16)]
        else:
            k_steps, sn, ghost = [0, 4, 8, 12], [4, 12], [(7, 0.25), (10, 0.25), (15, 0.3)]
            cl = [4, 12]
            if cb == 7:
                k_steps = [0, 4]
                sn = [4]
                ghost = [(i, 0.35 + 0.08 * (i - 8)) for i in range(8, 16)]
                oh = [2, 6]
        for st in k_steps:
            s.add("kick", b, st, kick)
            kicks.append(s.pos(b, st))
        for st in sn:
            s.add("snare", b, st, snare)
        for st, v in ghost:
            s.add("snare", b, st, snare, v)
        for st in cl:
            s.add("snare", b, st, clap, 0.6, 0.15)
        for st, v in ch:
            s.add("hats", b, st, hat, v, -0.2)
        for st in oh:
            s.add("hats", b, st, ohat, 0.55, 0.25)
        if cb == 0 and sec != 3:
            s.add("crash", b, 0, crash, 1.0, 0.1)

        # --- Bass ---
        frac = (cb + 0.0) / 8.0
        pat, acc, base, lvl = p1, acc1, 900.0, 1.0
        if sec == 0:
            base = 260.0 * (1400.0 / 260.0) ** frac
        elif sec == 1:
            base = 900.0
        elif sec == 2:
            pat, acc, base = p2, acc2, 1150.0
        elif sec == 3:
            if cb < 4:
                pat = None
            else:
                base, lvl = 180.0 * (900.0 / 180.0) ** ((cb - 4) / 4.0), 0.8
        else:
            pat, acc = (p2, acc2) if cb % 2 == 0 else (p1, acc1)
            base = 1450.0
        if pat is not None:
            for st, off in enumerate(pat):
                if off is None:
                    continue
                wob = 1.0 + 0.3 * np.sin(2 * np.pi * (b * 16 + st) / 64.0)
                rise = 1.0
                if sec in (0, 3):
                    rise = (1400.0 / 260.0 if sec == 0 else 5.0 ** 0.25) ** (st / 16.0 / (8.0 if sec == 0 else 1.0))
                note = v_acid(snap(root + off), int(0.8 * s.step), base * wob * rise, accent=st in acc)
                s.add("bass", b, st, note, lvl)

        # --- Stabs ---
        if sec in (1, 4):
            for st in stab_steps:
                s.add("stab", b, st, v_stab(chords[cb], int(0.9 * s.step)), 1.0 if st in (0, 6) else 0.75)

        # --- Melodie ---
        if sec in (2, 4) or (sec == 3 and cb < 6):
            soft = sec == 3
            for st, m, ln in lead_notes(cb):
                note = v_lead(m, int(ln * s.step * 0.9), bright=0.7 if soft else 1.0)
                s.add("lead", b, st, note, 0.9 if soft else 1.0)

        # --- Fläche im Zwischenteil ---
        if sec == 3:
            s.add("pad", b, 0, v_pad(chords[cb], s.bar, 1100.0 + 150.0 * cb, attack=0.35, release=0.9))

    # Rauschfahrt über die letzten vier Takte des Zwischenteils, endet genau auf Takt 32
    n = 4 * s.bar
    riser = svf(rng.standard_normal(n), expseg(n, 300.0, 6000.0), q=2.0, mode="bp", sr=SRM)
    riser *= (np.arange(n) / n) ** 2
    s.add("fx", 28, 0, fade(riser / np.max(np.abs(riser)), 0.01, 0.006, SRM))

    s.pingpong("stab", 3, feedback=0.4, wet=0.35, taps=4)
    s.pingpong("lead", 3, feedback=0.45, wet=0.4, taps=5)
    s.reverb("lead", rng, wet=0.2, decay=0.45)
    s.reverb("snare", rng, wet=0.12, decay=0.25, length=1.0)
    s.reverb("pad", rng, wet=0.3, decay=0.6)
    gains = {"kick": 1.0, "snare": 0.5, "hats": 0.13, "crash": 0.16, "bass": 0.42,
             "stab": 0.2, "lead": 0.2, "pad": 0.45, "fx": 0.16}
    duck = s.duck_curve(kicks, depth=0.5, tau=0.09)
    return s.master(gains, duck, ducked=("bass", "stab", "pad"), drive=1.4, peak_db=-3.0), s


def music_title(rng):
    """Titelmusik: 90 BPM, 16 Takte, a-Moll. Flächen, gedämpfter Achtelpuls, Herzschlag,
    einzelne Glockentöne, leiser Wind."""
    s = Song(90, 16, tail_s=9.0)
    kick = v_kick(soft=True)
    hat = v_hat(rng)
    # je zwei Takte ein Akkord: (Bass, Akkordtöne)
    prog = [(45, (57, 60, 64)), (41, (57, 60, 65)), (38, (57, 62, 65)), (40, (55, 59, 64)),
            (45, (57, 60, 64)), (41, (57, 60, 65)), (43, (55, 59, 62)), (40, (57, 59, 64))]
    for i, (bass, chord) in enumerate(prog):
        s.add("pad", 2 * i, 0, v_pad(chord, 2 * s.bar, 850.0, attack=1.2, release=1.6))
        s.add("pad_hell", 2 * i, 0, v_pad(chord, 2 * s.bar, 2400.0, attack=1.5, release=1.6))
        s.add("pad", 2 * i, 0, v_pad((bass - 12,), 2 * s.bar, 300.0, attack=0.8, release=1.2), 0.6)
        for b in (2 * i, 2 * i + 1):
            for st in range(0, 16, 2):
                v = (1.0, 0.45, 0.6, 0.45, 0.8, 0.45, 0.6, 0.5)[st // 2]
                s.add("pulse", b, st, v_pluck(bass, int(0.7 * s.step), cutoff=600.0, tau=0.14), v)
            s.add("kick", b, 0, kick, 1.0)
            s.add("kick", b, 3, kick, 0.6)
            s.add("tick", b, 4, hat, 0.6, -0.4)
            s.add("tick", b, 12, hat, 0.45, 0.4)
    bells = [(3, 8, 69), (6, 0, 76), (8, 0, 76), (9, 8, 74), (10, 0, 72), (11, 8, 69),
             (12, 0, 71), (13, 8, 74), (14, 0, 76), (15, 4, 71)]
    for b, st, m in bells:
        s.add("bell", b, st, v_bell(m), 1.0, 0.2 if st else -0.2)
    s.pingpong("bell", 6, feedback=0.45, wet=0.45, taps=5)
    s.reverb("bell", rng, wet=0.35, decay=0.8, length=3.0)
    s.pingpong("tick", 3, feedback=0.5, wet=0.5, taps=4)
    s.reverb("pad", rng, wet=0.25, decay=0.8, length=3.0)

    # helle Fläche blendet langsam ein und aus (eine Periode je 8 Takte, also schleifenfest)
    mix_gains = {"pad": 0.4, "pulse": 1.8, "kick": 0.7, "tick": 0.07, "bell": 0.2}
    out = np.zeros((s.length, 2))
    for name, g in mix_gains.items():
        out += g * s.folded(name)
    ph = np.arange(s.length) / (8.0 * s.bar)
    out += 0.3 * s.folded("pad_hell") * (0.5 - 0.5 * np.cos(2 * np.pi * ph))[:, None]
    for ch in range(2):
        wind = periodic_noise(s.length, SRM, 250.0, 2200.0, rng, tilt=-0.5)
        out[:, ch] += 0.035 * wind * (0.6 + 0.4 * np.sin(2 * np.pi * ph * 2.0 + ch))
    out /= np.max(np.abs(out))
    out = np.tanh(1.2 * out) / np.tanh(1.2)
    out -= np.mean(out, axis=0)
    return out * lin(-4.0), s


def music_highscore(rng):
    """Bestenliste: 105 BPM, 16 Takte, C-Dur/a-Moll. Entspannter Halbzeit-Beat,
    Akkordbrechungen, in der zweiten Hälfte eine breite Siegermelodie."""
    s = Song(105, 16, tail_s=7.0)
    kick, snare = v_kick(), v_snare(rng)
    hat, ohat, crash = v_hat(rng), v_hat(rng, True), v_crash(rng)
    kicks = []
    prog = [(41, (57, 60, 65)), (43, (55, 59, 62)), (45, (57, 60, 64)), (45, (57, 60, 64)),
            (41, (57, 60, 65)), (43, (55, 59, 62)), (48, (55, 60, 64)), (48, (55, 60, 64))]
    melody = {
        8: [(0, 72, 3), (4, 69, 2), (8, 72, 6)],
        9: [(0, 74, 3), (4, 71, 2), (8, 74, 6)],
        10: [(0, 76, 3), (4, 72, 2), (8, 76, 4), (12, 79, 4)],
        11: [(0, 76, 10)],
        12: [(0, 77, 3), (4, 76, 2), (8, 72, 6)],
        13: [(0, 74, 3), (4, 76, 2), (8, 79, 6)],
        14: [(0, 84, 12)],
        15: [(0, 79, 4), (4, 76, 4), (8, 72, 6)],
    }
    for b in range(s.bars):
        bass, chord = prog[b % 8]
        for st in (0, 7, 10):
            s.add("kick", b, st, kick)
            kicks.append(s.pos(b, st))
        for st in (4, 12):
            s.add("snare", b, st, snare)
        if b % 8 == 7:
            for st, v in ((13, 0.3), (14, 0.45), (15, 0.6)):
                s.add("snare", b, st, snare, v)
        for st in range(0, 16, 2):
            s.add("hats", b, st, hat, 0.6 if st % 4 == 0 else 0.4, -0.2)
        s.add("hats", b, 14, ohat, 0.5, 0.25)
        if b % 8 == 0:
            s.add("crash", b, 0, crash, 1.0, 0.1)
        for st, off in ((0, 0), (3, 0), (6, 12), (8, 0), (11, 0), (14, 12)):
            s.add("bass", b, st, v_pluck(bass - 12 + off, int(1.6 * s.step), cutoff=700.0, tau=0.22))
        s.add("pad", b, 0, v_pad(chord, s.bar, 1500.0, attack=0.15, release=0.6))
        for i, idx in enumerate((0, 1, 2, 1, 0, 1, 2, 1)):
            note = v_lead(chord[idx] + 12, int(0.8 * s.step), cutoff=2200.0)
            s.add("arp", b, 2 * i, note, 1.0 if i % 2 == 0 else 0.75, -0.3 if i % 2 else 0.3)
        for st, m, ln in melody.get(b, []):
            s.add("lead", b, st, v_lead(m, int(ln * s.step * 0.92), cutoff=2400.0))
            s.add("lead", b, st, v_lead(m - 12, int(ln * s.step * 0.92), cutoff=1800.0), 0.5)
    s.pingpong("arp", 3, feedback=0.4, wet=0.4, taps=4)
    s.pingpong("lead", 3, feedback=0.35, wet=0.3, taps=4)
    s.reverb("lead", rng, wet=0.25, decay=0.5)
    s.reverb("snare", rng, wet=0.15, decay=0.3, length=1.2)
    s.reverb("pad", rng, wet=0.2, decay=0.5)
    gains = {"kick": 0.9, "snare": 0.45, "hats": 0.1, "crash": 0.13, "bass": 1.2,
             "pad": 0.32, "arp": 0.15, "lead": 0.22}
    duck = s.duck_curve(kicks, depth=0.35, tau=0.1)
    return s.master(gains, duck, ducked=("bass", "pad"), drive=1.3, peak_db=-3.5), s


MUSIC = {"music_game": music_game, "music_title": music_title, "music_highscore": music_highscore}
LOOPS = {"engine"} | set(MUSIC)
# Vorbis-Qualität je Stück. Die leise Titelmusik bekommt 8: bei 5 blieb an der Schleifennaht ein
# messbarer Kodierfehler (Steigungssprung etwa dreimal so groß wie in der Umgebung).
MUSIC_QUALITY = {"music_title": 8}

# Sollwerte für die Prüfung: (kürzeste Dauer, längste Dauer, höchster Spitzenpegel in dBFS)
SPEC = {
    "laser": (0.12, 0.18, -5.5), "rocket": (0.6, 0.8, -3.5), "empty": (0.03, 0.12, -11.5),
    "lock": (0.1, 0.25, -10.5), "hit": (0.12, 0.18, -7.5), "explosion": (0.8, 1.0, -2.5),
    "explosion_big": (1.8, 2.2, -2.5), "enemy_shot": (0.25, 0.35, -5.5),
    "player_hit": (0.35, 0.45, -3.5), "wall_hit": (0.25, 0.35, -4.5), "crash": (0.5, 0.7, -2.5),
    "alarm": (1.1, 1.3, -9.5), "task_start": (0.4, 0.6, -8.5), "task_done": (0.8, 1.0, -7.5),
    "gate_open": (0.7, 0.9, -5.5), "respawn": (0.6, 0.8, -6.5), "level_done": (2.0, 2.5, -6.5),
    "game_over": (2.0, 2.5, -6.5), "ui_move": (0.01, 0.06, -15.5), "ui_ok": (0.05, 0.15, -13.5),
    "score_fall": (0.5, 0.7, -7.5), "score_slam": (0.9, 1.1, -2.5),
    "letters_scatter": (1.1, 1.3, -5.5), "engine": (2.0, 2.0, -8.5),
    "music_game": (55.0, 70.0, -2.0), "music_title": (30.0, 60.0, -2.0),
    "music_highscore": (15.0, 45.0, -2.0),
}
# Erwartete Schleifenlängen der Musik in Abtastwerten (Takte * 16 Schritte * Schrittlänge)
MUSIC_FRAMES = {"music_game": 40 * 16 * 4725, "music_title": 16 * 16 * 7350,
                "music_highscore": 16 * 16 * 6300}


# ---------------------------------------------------------------------------
# Schreiben, Lesen, Prüfen
# ---------------------------------------------------------------------------

def write_wav(path, x, sr, loop=False):
    """Schreibt 16-Bit-PCM. Bei loop=True kommt ein smpl-Block mit einer Vorwärtsschleife über
    die ganze Datei dazu. Godot liest ihn beim Import (Loop Mode "Detect from WAV") und stellt
    Schleifenart und Schleifenende dann selbst richtig ein, auch bei komprimiertem Import (QOA)."""
    pcm = np.clip(np.round(x * 32767.0), -32768, 32767).astype("<i2")
    ch = 1 if pcm.ndim == 1 else pcm.shape[1]
    data = pcm.tobytes()
    fmt = struct.pack("<HHIIHH", 1, ch, sr, sr * ch * 2, ch * 2, 16)
    chunks = b"fmt " + struct.pack("<I", len(fmt)) + fmt + b"data" + struct.pack("<I", len(data)) + data
    if loop:
        smpl = struct.pack("<9I", 0, 0, int(round(1e9 / sr)), 60, 0, 0, 0, 1, 0)
        smpl += struct.pack("<6I", 0, 0, 0, len(pcm) - LOOP_END_OFFSET, 0, 0)
        chunks += b"smpl" + struct.pack("<I", len(smpl)) + smpl
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 4 + len(chunks)) + b"WAVE" + chunks)


def read_wav(path):
    with wave.open(path, "rb") as w:
        ch, sr = w.getnchannels(), w.getframerate()
        pcm = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2")
    return (pcm.reshape(-1, ch) if ch > 1 else pcm), sr


def encode_ogg(wav_path, ogg_path, quality=5):
    """WAV nach OGG Vorbis. Die bitexact-Schalter halten die Datei von Lauf zu Lauf gleich."""
    cmd = [FFMPEG, "-y", "-v", "error", "-i", wav_path, "-map_metadata", "-1",
           "-fflags", "+bitexact", "-flags:a", "+bitexact",
           "-c:a", "libvorbis", "-q:a", str(quality), ogg_path]
    subprocess.run(cmd, check=True)


def decode_ogg(ogg_path):
    cmd = [FFMPEG, "-v", "error", "-i", ogg_path, "-f", "s16le", "-acodec", "pcm_s16le", "-"]
    raw = subprocess.run(cmd, check=True, capture_output=True).stdout
    probe = subprocess.run([FFMPEG, "-hide_banner", "-i", ogg_path], capture_output=True, text=True).stderr
    sr = 44100
    for part in probe.split(","):
        if part.strip().endswith(" Hz"):
            sr = int(part.strip().split()[0])
    return np.frombuffer(raw, dtype="<i2").reshape(-1, 2), sr


def seam(pcm):
    """Nahtprüfung einer Schleife. Vergleicht den Sprung vom letzten zum ersten Abtastwert
    und den Knick in der Steigung mit dem, was im Inneren der Datei ohnehin vorkommt.
    Rückgabe: (Sprung/RMS der Nachbarschritte, Sprung/größter Nachbarschritt,
               Knick/größter Knick im Inneren). Werte bis etwa 1 sind unauffällig."""
    x = pcm.astype(float)
    if x.ndim == 1:
        x = x[:, None]
    d1 = np.diff(x, axis=0)
    d2 = np.diff(x, 2, axis=0)
    jump = np.abs(x[0] - x[-1])
    kink = np.maximum(np.abs((x[0] - x[-1]) - (x[-1] - x[-2])), np.abs((x[1] - x[0]) - (x[0] - x[-1])))
    rms_d1 = np.sqrt(np.mean(d1 ** 2, axis=0)) + 1e-9
    return (float(np.max(jump / rms_d1)), float(np.max(jump / (np.max(np.abs(d1), axis=0) + 1e-9))),
            float(np.max(kink / (np.max(np.abs(d2), axis=0) + 1e-9))))


def analyse(name, out_dir):
    """Liest die fertige Datei von der Platte und misst sie."""
    is_music = name in MUSIC
    path = os.path.join(out_dir, name + (".ogg" if is_music else ".wav"))
    if not os.path.exists(path):
        return None
    pcm, sr = decode_ogg(path) if is_music else read_wav(path)
    x = pcm.astype(float) / 32768.0
    frames = len(pcm)
    spec = np.abs(np.fft.rfft(x if x.ndim == 1 else x.mean(axis=1))) ** 2
    freqs = np.fft.rfftfreq(frames, 1.0 / sr)
    res = {
        "name": name, "file": os.path.basename(path), "sr": sr, "ch": 1 if pcm.ndim == 1 else pcm.shape[1],
        "frames": frames, "dur": frames / sr, "peak": db(np.max(np.abs(x))),
        "rms": db(np.sqrt(np.mean(x ** 2))), "dc": float(np.max(np.abs(np.mean(x, axis=0)))),
        "clip": int(np.sum(np.abs(pcm.astype(int)) >= 32767)),
        "hf": 100.0 * float(np.sum(spec[freqs > 9000.0]) / max(np.sum(spec), 1e-12)),
        "seam": seam(pcm) if name in LOOPS else None, "size": os.path.getsize(path), "warn": [],
    }
    lo, hi, pk = SPEC[name]
    if not (lo - 1e-6 <= res["dur"] <= hi + 1e-6):
        res["warn"].append("Dauer")
    if res["peak"] > pk + 0.05:
        res["warn"].append("Pegel")
    if res["clip"]:
        res["warn"].append("Clipping")
    if res["dc"] > 0.002:
        res["warn"].append("DC")
    if res["hf"] > 5.0:
        res["warn"].append("Höhen")
    if res["seam"] and (res["seam"][1] > 1.0 or res["seam"][2] > 1.0):
        res["warn"].append("Naht")
    if is_music and frames != MUSIC_FRAMES[name]:
        res["warn"].append("Länge %d statt %d" % (frames, MUSIC_FRAMES[name]))
    if not is_music and (sr != SR or res["ch"] != 1):
        res["warn"].append("Format")
    return res


def print_table(rows):
    print()
    print("%-16s %5s %2s %8s %8s %8s %9s %5s %6s  %-22s %s" % (
        "Name", "Hz", "K", "Dauer s", "Spitze", "RMS", "DC", "Clip", ">9k %", "Naht (rms/max/Knick)", "Hinweis"))
    print("-" * 118)
    for r in rows:
        sm = "%.3f / %.3f / %.3f" % r["seam"] if r["seam"] else ""
        print("%-16s %5d %2d %8.3f %8.2f %8.2f %9.5f %5d %6.2f  %-22s %s" % (
            r["name"], r["sr"], r["ch"], r["dur"], r["peak"], r["rms"], r["dc"], r["clip"], r["hf"],
            sm, ", ".join(r["warn"]) or "ok"))
    print()
    print("Spitze und RMS in dBFS. Naht: Sprung Ende->Anfang geteilt durch RMS bzw. Maximum der")
    print("Schritte zwischen Nachbarwerten, Knick = Steigungssprung an der Naht geteilt durch den")
    print("größten Steigungssprung im Inneren. Werte bis etwa 1 heißen: die Naht fällt nicht auf.")


def main():
    ap = argparse.ArgumentParser(description="Erzeugt Toneffekte und Musik des Spiels.")
    ap.add_argument("--only", action="append", default=[], help="nur diesen Klang erzeugen (mehrfach möglich)")
    ap.add_argument("--out", default=OUT_DIR, help="Zielverzeichnis (Standard: game/assets/audio)")
    ap.add_argument("--check", action="store_true", help="nichts erzeugen, nur vorhandene Dateien prüfen")
    args = ap.parse_args()
    names = list(EFFECTS) + list(MUSIC)
    for n in args.only:
        if n not in names:
            sys.exit("Unbekannter Klang: %s (bekannt: %s)" % (n, ", ".join(names)))
    todo = args.only or names
    os.makedirs(args.out, exist_ok=True)

    if not args.check:
        for name in todo:
            rng = rng_for(name)
            if name in EFFECTS:
                write_wav(os.path.join(args.out, name + ".wav"), EFFECTS[name](rng), SR, loop=name in LOOPS)
            else:
                mix, song = MUSIC[name](rng)
                assert len(mix) == MUSIC_FRAMES[name]
                with tempfile.TemporaryDirectory() as tmp:
                    wav = os.path.join(tmp, name + ".wav")
                    write_wav(wav, mix, SRM)
                    encode_ogg(wav, os.path.join(args.out, name + ".ogg"), MUSIC_QUALITY.get(name, 5))
            print("erzeugt:", name, flush=True)

    rows = [r for r in (analyse(n, args.out) for n in todo) if r]
    print_table(rows)
    missing = [n for n in todo if not any(r["name"] == n for r in rows)]
    if missing:
        print("FEHLT:", ", ".join(missing))
    bad = [r["name"] for r in rows if r["warn"]]
    if bad or missing:
        print("Auffällig:", ", ".join(bad + missing))
        sys.exit(1)
    print("Alle %d Dateien im Sollbereich." % len(rows))


if __name__ == "__main__":
    main()

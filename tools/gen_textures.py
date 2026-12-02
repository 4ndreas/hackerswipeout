#!/usr/bin/env python3
"""Erzeugt die Platzhalter-Texturen des Tracks (64 x 64, grobe Pixel, wiederholbar).
Aufruf: python3 tools/gen_textures.py   (schreibt nach game/assets/textures)
Farben nach den Filmstandbildern: Mauve und Rosa, schwarze Schatten, Warnstreifen-Gelb, Cremeweiss."""
import os, random
from PIL import Image

OUT = os.path.join(os.path.dirname(__file__), "..", "game", "assets", "textures")
os.makedirs(OUT, exist_ok=True)
random.seed(1995)
N = 64

def noise(c, amt):
    d = random.randint(-amt, amt)
    return tuple(max(0, min(255, v + d)) for v in c)

def save(img, name):
    img.save(os.path.join(OUT, name))
    print("geschrieben", name)

# Fahrbahn: dunkles Mauve, Plattenfugen, cremefarbene Linie an der Kachelkante (u = 0)
img = Image.new("RGB", (N, N))
for y in range(N):
    for x in range(N):
        c = (74, 44, 86)
        if (x // 16 + y // 32) % 2 == 0:
            c = (86, 50, 96)
        c = noise(c, 5)
        if x % 16 == 0 or y % 32 == 0:
            c = (48, 26, 58)
        if x in (0, 1) and (y % 32) < 20:
            c = (236, 222, 190)
        if 30 <= x <= 33 and 4 <= y % 32 <= 9:
            c = (150, 70, 120)
        img.putpixel((x, y), c)
save(img, "track_floor.png")

# Warnstreifen: gelb-schwarze Schrägstreifen
img = Image.new("RGB", (N, N))
for y in range(N):
    for x in range(N):
        on = ((x + y) // 16) % 2 == 0
        c = (245, 208, 40) if on else (24, 16, 22)
        img.putpixel((x, y), noise(c, 4))
save(img, "track_curb.png")

# Bande: x = 0 ist die Oberkante. Rosa Flächen, cremefarbener Streifen oben, dunkler Fuss, Pfeilmuster
img = Image.new("RGB", (N, N))
for y in range(N):
    for x in range(N):
        c = (232, 110, 160)
        if x < 6:
            c = (240, 226, 196)
        elif x < 9:
            c = (60, 20, 50)
        elif x > 54:
            c = (110, 40, 90)
        yy = y % 32
        if 20 <= x <= 44 and abs((x - 32)) + abs(yy - 16) * 2 < 12:
            c = (160, 50, 110)
        if y % 32 == 0:
            c = (120, 44, 92)
        img.putpixel((x, y), noise(c, 5))
save(img, "track_wall.png")

# Rumpf und Pfeiler: dunkles Grauviolett mit Plattenfugen
img = Image.new("RGB", (N, N))
for y in range(N):
    for x in range(N):
        c = (58, 46, 66)
        if x % 32 == 0 or y % 16 == 0:
            c = (30, 22, 36)
        if (x // 32 + y // 16) % 3 == 0:
            c = tuple(v + 10 for v in c)
        img.putpixel((x, y), noise(c, 4))
save(img, "track_hull.png")

# Tunnel: fast schwarz, helle Lichtbänder quer zur Flugrichtung
img = Image.new("RGB", (N, N))
for y in range(N):
    for x in range(N):
        c = (30, 16, 34)
        if x % 32 == 0:
            c = (16, 8, 20)
        yy = y % 32
        if yy in (0, 1):
            c = (255, 236, 200)
        elif yy in (2, 3, 31, 30):
            c = (230, 90, 140)
        img.putpixel((x, y), noise(c, 3))
save(img, "track_tunnel.png")

# Weisses Pixel als Standardtextur
Image.new("RGB", (4, 4), (255, 255, 255)).save(os.path.join(OUT, "white.png"))

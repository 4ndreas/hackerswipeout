#!/usr/bin/env python3
"""Baut alle Low-Poly-Modelle fuer "Hackers Wipeout" von Grund auf neu.

Aufruf (aus dem Projektordner):
    python3 blender/build_models.py                 # alle Modelle
    python3 blender/build_models.py --only gate     # nur eines (mehrere mit Komma)
    blender --background --python blender/build_models.py -- --only gate

Ergebnis je Modell:
    blender/<name>.blend              Blender-Quelle (ausserhalb des Godot-Projekts)
    game/assets/models/<name>.glb     Export fuer Godot

WICHTIG: Alle Koordinaten in diesem Skript sind GODOT-Koordinaten in Metern:
    x = seitlich (rechts positiv), y = oben, z = zum Betrachter.
    Die Vorderseite eines Modells zeigt nach +z, der Spieler fliegt in Richtung -z.
Die Umrechnung nach Blender (Z oben, Vorderseite -Y) passiert erst beim Erzeugen der Objekte.

Farben stehen als sRGB-Hexwerte im Skript und landen als Vertex-Farben (COLOR_0) im glTF.
Es gibt keine Texturen. Objekte mit "_glow" im Namen rendert das Spiel ohne Schattierung.
Zum Farbraum siehe LINEAR_COLORS weiter unten.
"""

import argparse
import json
import math
import os
import random
import struct
import sys

import bpy
import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
BLEND_DIR = HERE
GLB_DIR = os.path.normpath(os.path.join(HERE, "..", "game", "assets", "models"))

# Farbraum der Vertex-Farben. Laut glTF-Norm sind Vertex-Farben linear. Der Compatibility-Renderer
# (OpenGL) von Godot gibt sie mit dem Retro-Shader des Spiels aber unveraendert auf den Bildschirm
# (gemessen: gespeicherter Wert = Pixelwert, ebenso bei den tint-Farben von Kit.box). Deshalb werden
# hier die sRGB-Zahlen direkt gespeichert. Nur auf True stellen, wenn das Spiel auf Forward+/Mobile
# wechselt und die Farben dort zu hell aussehen.
LINEAR_COLORS = False

# Das Spiel rendert _glow-Objekte mit emission = 1.4, also Farbe * (1 + 1.4).
# Damit der Farbton im Spiel dem Hexwert entspricht, werden Glow-Farben vorab durch diesen
# Faktor geteilt. Auf 1.0 setzen, wenn die Vertex-Farben unveraendert gespeichert werden sollen.
GLOW_GAIN = 2.4

# ---------------------------------------------------------------------------------------------
# Farben
# ---------------------------------------------------------------------------------------------

def _lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def col(hexstr):
    """sRGB-Hex ("#rrggbb") -> Vertex-Farbe fuer normale Flaechen."""
    h = hexstr.lstrip("#")
    rgb = tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
    return tuple(_lin(c) for c in rgb) if LINEAR_COLORS else rgb


def glow(hexstr):
    """sRGB-Hex -> Vertex-Farbe fuer _glow-Objekte (um GLOW_GAIN vorkompensiert)."""
    return tuple(c / GLOW_GAIN for c in col(hexstr))


BLACK = col("#0c0610")
DARK = col("#1a0c1e")
DARK2 = col("#2a1830")
DARK3 = col("#3a2444")
PURPLE = col("#4a2458")
MAUVE = col("#a86a98")
MAUVE_D = col("#7a4470")
PINK = col("#e8709a")
PINK_L = col("#f29ab4")
MAGENTA = col("#c8327a")
RED = col("#d81e28")
RED_D = col("#96141e")
CREAM = col("#f2e2b8")
YELLOW = col("#f5c81e")
ORANGE = col("#f07818")
HAZ_Y = col("#f0c020")
HAZ_K = col("#140a14")

G_GREEN = glow("#40ff60")
G_RED = glow("#ff2a20")
G_YELLOW = glow("#ffd640")
G_CREAM = glow("#fff0c0")
G_PINK = glow("#ff50a0")
G_ORANGE = glow("#ff8020")
G_CYAN = glow("#40f0e0")
G_MAGENTA = glow("#e02890")
G_PURPLE = glow("#3a1450")
G_WHITE = glow("#ffffff")

# ---------------------------------------------------------------------------------------------
# Geometrie-Helfer
# ---------------------------------------------------------------------------------------------

def V(p):
    return Vector((float(p[0]), float(p[1]), float(p[2])))


def lerp(a, b, t):
    return V(a) + (V(b) - V(a)) * t


def _newell(pts):
    n = Vector((0.0, 0.0, 0.0))
    for i, a in enumerate(pts):
        b = pts[(i + 1) % len(pts)]
        n.x += (a.y - b.y) * (a.z + b.z)
        n.y += (a.z - b.z) * (a.x + b.x)
        n.z += (a.x - b.x) * (a.y + b.y)
    return n


def _basis(facing):
    """Ebenen-Basis (ex, ey) zu einer Blickrichtung; fuer facing = +z gilt ex = +x, ey = +y."""
    f = V(facing).normalized()
    h = Vector((0, 1, 0)) if abs(f.y) < 0.95 else Vector((0, 0, -1))
    ex = h.cross(f).normalized()
    ey = f.cross(ex).normalized()
    return ex, ey, f


def offset_polyline(pts, dist, closed, away_from):
    """Verschiebt einen 2D-Linienzug (x, y) um dist nach aussen (weg von away_from), mit Gehrung."""
    n = len(pts)
    segs = n if closed else n - 1
    normals = []
    for i in range(segs):
        a, b = pts[i], pts[(i + 1) % n]
        dx, dy = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(dx, dy)
        nx, ny = dy / ln, -dx / ln
        mx, my = (a[0] + b[0]) * 0.5 - away_from[0], (a[1] + b[1]) * 0.5 - away_from[1]
        if nx * mx + ny * my < 0:
            nx, ny = -nx, -ny
        normals.append((nx, ny))
    out = []
    for i in range(n):
        if closed:
            n1, n2 = normals[(i - 1) % segs], normals[i % segs]
        else:
            n1 = normals[max(i - 1, 0)]
            n2 = normals[min(i, segs - 1)]
        d = 1.0 + n1[0] * n2[0] + n1[1] * n2[1]
        out.append((pts[i][0] + (n1[0] + n2[0]) / d * dist, pts[i][1] + (n1[1] + n2[1]) / d * dist))
    return out


class Part:
    """Ein Mesh-Objekt. Sammelt Flaechen in Godot-Weltkoordinaten.

    pivot:  Objektursprung in Godot-Weltkoordinaten (z. B. Drehpunkt des Geschuetzkopfs)
    parent: uebergeordnetes Part (wird im glb ein Kindknoten)
    """

    def __init__(self, name, pivot=(0, 0, 0), parent=None):
        self.name = name
        self.pivot = V(pivot)
        self.parent = parent
        self.verts = []
        self.faces = []
        self.cols = []

    # -- Grundbausteine ------------------------------------------------------------------------

    def poly(self, pts, color, facing):
        """Ebene konvexe Flaeche; die Normale zeigt in Richtung facing."""
        pts = [V(p) for p in pts]
        n = _newell(pts)
        if n.length < 1e-10:
            return
        if n.dot(V(facing)) < 0:
            pts.reverse()
        base = len(self.verts)
        self.verts.extend(pts)
        self.faces.append(list(range(base, base + len(pts))))
        self.cols.append(color)

    def solid(self, pts, faces, colors):
        """Konvexer Koerper: Flaechen werden so gedreht, dass die Normalen vom Schwerpunkt weg zeigen."""
        pts = [V(p) for p in pts]
        c = sum(pts, Vector((0, 0, 0))) / len(pts)
        for face, color in zip(faces, colors):
            if color is None:
                continue
            fp = [pts[i] for i in face]
            fc = sum(fp, Vector((0, 0, 0))) / len(fp)
            self.poly(fp, color, fc - c)

    def hexa(self, p, color, colors=None):
        """Hexaeder aus 8 Punkten: p[0..3] = Ring unten/hinten, p[4..7] = Ring gegenueber (gleiche Reihenfolge).
        colors: optional 6 Farben fuer [Ring0, Ring1, Seite 0-1, Seite 1-2, Seite 2-3, Seite 3-0]; None laesst die Flaeche weg."""
        faces = [[0, 1, 2, 3], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]
        self.solid(p, faces, colors if colors else [color] * 6)

    def box(self, center, size, color, colors=None):
        """Achsparalleler Quader. colors: dict mit Schluesseln '+x','-x','+y','-y','+z','-z' (None = Flaeche weglassen)."""
        cx, cy, cz = center
        hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2
        p = [(cx + sx * hx, cy + sy * hy, cz + sz * hz) for sz in (-1, 1) for sy in (-1, 1) for sx in (-1, 1)]
        faces = {"-z": [0, 1, 3, 2], "+z": [4, 5, 7, 6], "-y": [0, 1, 5, 4], "+y": [2, 3, 7, 6], "-x": [0, 2, 6, 4], "+x": [1, 3, 7, 5]}
        keys = list(faces)
        cols = [(colors[k] if colors and k in colors else color) for k in keys]
        self.solid(p, [faces[k] for k in keys], cols)

    def frustum(self, y0, half0, y1, half1, color, colors=None, center=(0, 0)):
        """Pyramidenstumpf entlang y mit quadratischem (oder rechteckigem: half = (hx, hz)) Querschnitt.
        colors: dict wie bei box."""
        def ring(y, h):
            hx, hz = (h, h) if not isinstance(h, (tuple, list)) else h
            return [(center[0] + sx * hx, y, center[1] + sz * hz) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        p = ring(y0, half0) + ring(y1, half1)
        keys = ["-y", "+y", "-z", "+x", "+z", "-x"]
        cols = [(colors[k] if colors and k in colors else color) for k in keys]
        self.hexa(p, color, cols)

    def prism(self, profile, axis, a0, a1, color, cap0="same", cap1="same", side_colors=None):
        """Extrudiert ein konvexes 2D-Profil entlang einer Achse von a0 bis a1.
        axis 'z': Profil (x, y); axis 'x': Profil (z, y); axis 'y': Profil (x, z).
        cap0/cap1: Farbe der Deckflaechen, "same" = color, None = offen."""
        def p3(u, v, a):
            return {"z": (u, v, a), "x": (a, v, u), "y": (u, a, v)}[axis]
        n = len(profile)
        pts = [p3(u, v, a0) for u, v in profile] + [p3(u, v, a1) for u, v in profile]
        faces = [list(range(n)), list(range(n, 2 * n))]
        cols = [color if cap0 == "same" else cap0, color if cap1 == "same" else cap1]
        for i in range(n):
            j = (i + 1) % n
            faces.append([i, j, n + j, n + i])
            cols.append(side_colors[i] if side_colors else color)
        self.solid(pts, faces, cols)

    def beam(self, p0, p1, width, depth, color, colors=None):
        """Balken zwischen zwei Punkten. width liegt quer zur Richtung in der x/y-Ebene, depth entlang z
        (bei Balken entlang z: width entlang x, depth entlang y)."""
        p0, p1 = V(p0), V(p1)
        d = (p1 - p0).normalized()
        hint = Vector((0, 0, 1)) if abs(d.z) < 0.95 else Vector((0, 1, 0))
        u = hint.cross(d).normalized() * (width / 2)
        v = d.cross(u).normalized() * (depth / 2)
        ring = [-u - v, u - v, u + v, -u + v]
        self.hexa([p0 + r for r in ring] + [p1 + r for r in ring], color, colors)

    def cyl(self, p0, p1, radius, n, color, cap0="same", cap1="same", radius1=None, phase=0.5):
        """n-eckiger Zylinder (oder Kegelstumpf mit radius1) zwischen zwei Punkten."""
        p0, p1 = V(p0), V(p1)
        ex, ey, _ = _basis(p1 - p0)
        r1 = radius if radius1 is None else radius1
        ring = [(math.cos((i + phase) * math.tau / n), math.sin((i + phase) * math.tau / n)) for i in range(n)]
        pts = [p0 + (ex * c + ey * s) * radius for c, s in ring] + [p1 + (ex * c + ey * s) * r1 for c, s in ring]
        faces = [list(range(n)), list(range(n, 2 * n))]
        cols = [color if cap0 == "same" else cap0, color if cap1 == "same" else cap1]
        for i in range(n):
            j = (i + 1) % n
            faces.append([i, j, n + j, n + i])
            cols.append(color)
        self.solid(pts, faces, cols)

    def disc(self, center, r0, r1, n, color, facing=(0, 0, 1), a0=0.0, a1=360.0, seg0=0, seg1=None):
        """Flacher Ring (r0..r1) oder Scheibe (r0 = 0) aus n Segmenten. seg0..seg1 waehlt einen Teil der Segmente."""
        ex, ey, f = _basis(facing)
        c = V(center)
        seg1 = n if seg1 is None else seg1
        for i in range(seg0, seg1):
            b0 = math.radians(a0 + (a1 - a0) * i / n)
            b1 = math.radians(a0 + (a1 - a0) * (i + 1) / n)
            d0 = ex * math.cos(b0) + ey * math.sin(b0)
            d1 = ex * math.cos(b1) + ey * math.sin(b1)
            if r0 <= 1e-9:
                self.poly([c, c + d0 * r1, c + d1 * r1], color, f)
            else:
                self.poly([c + d0 * r0, c + d0 * r1, c + d1 * r1, c + d1 * r0], color, f)

    def fan(self, center, pts, color, facing):
        """Faecher aus Dreiecken um center (fuer sternfoermige, nicht konvexe Umrisse)."""
        for i in range(len(pts)):
            self.poly([center, pts[i], pts[(i + 1) % len(pts)]], color, facing)

    def ring_fill(self, outer, inner, color, facing, center=None):
        """Fuellt die Flaeche zwischen zwei geschlossenen Umrissen (beide sternfoermig um center, gleiche Ebene)."""
        outer, inner = [V(p) for p in outer], [V(p) for p in inner]
        c = V(center) if center is not None else sum(inner, Vector((0, 0, 0))) / len(inner)
        ex, ey, f = _basis(facing)

        def ang(p):
            d = p - c
            return math.atan2(d.dot(ey), d.dot(ex)) % math.tau

        def sort(loop):
            k = min(range(len(loop)), key=lambda i: ang(loop[i]))
            loop = loop[k:] + loop[:k]
            if len(loop) > 2 and ang(loop[1]) > ang(loop[-1]):
                loop = [loop[0]] + loop[:0:-1]
            return loop
        outer, inner = sort(outer), sort(inner)
        ao = [ang(p) for p in outer] + [math.tau + ang(outer[0])]
        ai = [ang(p) for p in inner] + [math.tau + ang(inner[0])]
        i = j = 0
        while i < len(outer) or j < len(inner):
            o0, i0 = outer[i % len(outer)], inner[j % len(inner)]
            if j >= len(inner) or (i < len(outer) and ao[i + 1] <= ai[j + 1]):
                self.poly([o0, outer[(i + 1) % len(outer)], i0], color, f)
                i += 1
            else:
                self.poly([o0, inner[(j + 1) % len(inner)], i0], color, f)
                j += 1

    def stripes(self, p0, p1, up, n, color_a, color_b, facing, slant=1.0):
        """Warnstreifen als echte Flaechen: Rechteck mit Unterkante p0..p1 und Hoehenvektor up,
        n Felder, um slant Feldbreiten geneigt. Die Felder ueberlappen nicht (kein Z-Fighting)."""
        p0, p1, up = V(p0), V(p1), V(up)
        ext = int(math.ceil(abs(slant))) + 1
        for k in range(-ext, n + ext):
            quad = [(k / n, 0.0), ((k + 1) / n, 0.0), ((k + 1 + slant) / n, 1.0), ((k + slant) / n, 1.0)]
            for lim, sign in ((0.0, 1.0), (1.0, -1.0)):
                clipped = []
                for a, b in zip(quad, quad[1:] + quad[:1]):
                    da, db = (a[0] - lim) * sign, (b[0] - lim) * sign
                    if da >= 0:
                        clipped.append(a)
                    if (da > 0 > db) or (da < 0 < db):
                        t = da / (da - db)
                        clipped.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
                quad = clipped
                if len(quad) < 3:
                    break
            if len(quad) >= 3:
                self.poly([p0 + (p1 - p0) * u + up * v for u, v in quad], color_a if k % 2 == 0 else color_b, facing)

    def loft(self, sections, color_fn, cap0=None, cap1=None):
        """Verbindet Querschnitte (Listen gleich vieler Punkte) mit Dreiecken.
        color_fn(abschnitt, seite) liefert die Farbe. Normalen zeigen vom Gesamtschwerpunkt weg."""
        secs = [[V(p) for p in s] for s in sections]
        allp = [p for s in secs for p in s]
        c = sum(allp, Vector((0, 0, 0))) / len(allp)
        n = len(secs[0])
        for k in range(len(secs) - 1):
            a, b = secs[k], secs[k + 1]
            for i in range(n):
                j = (i + 1) % n
                color = color_fn(k, i)
                if color is None:
                    continue
                for tri in ([a[i], a[j], b[j]], [a[i], b[j], b[i]]):
                    tc = (tri[0] + tri[1] + tri[2]) / 3
                    self.poly(tri, color, tc - c)
        for sec, cap in ((secs[0], cap0), (secs[-1], cap1)):
            if cap is not None:
                sc = sum(sec, Vector((0, 0, 0))) / n
                self.fan(sc, sec, cap, sc - c)


def member_pt(inner, outer, i, t, s):
    """Punkt auf einem Rahmenglied i: t laeuft entlang (0..1), s quer von innen (0) nach aussen (1)."""
    j = (i + 1) % len(inner)
    a = (inner[i][0] + (inner[j][0] - inner[i][0]) * t, inner[i][1] + (inner[j][1] - inner[i][1]) * t)
    b = (outer[i][0] + (outer[j][0] - outer[i][0]) * t, outer[i][1] + (outer[j][1] - outer[i][1]) * t)
    return (a[0] + (b[0] - a[0]) * s, a[1] + (b[1] - a[1]) * s)


def member_block(part, inner, outer, i, t0, t1, s0, s1, z0, z1, color, **kw):
    prof = [member_pt(inner, outer, i, t0, s0), member_pt(inner, outer, i, t1, s0),
            member_pt(inner, outer, i, t1, s1), member_pt(inner, outer, i, t0, s1)]
    part.prism(prof, "z", z0, z1, color, **kw)


def mirror_x(pts):
    return [(-p[0],) + tuple(p[1:]) for p in pts]


# ---------------------------------------------------------------------------------------------
# Modelle
# ---------------------------------------------------------------------------------------------

def build_cockpit():
    """Cockpit von innen. Kamera im Ursprung, Blick nach -z. Entworfen im Tangens-Raum:
    X = x/Entfernung, Y = y/Entfernung. Bei FOV 74 ist der Bildrand bei X = 1.34, Y = -0.754,
    bei FOV 94 bei X = 1.906, Y = -1.072."""
    dash = Part("Dash")
    green = Part("Lamps_green_glow")
    red = Part("Lamps_red_glow")
    amber = Part("Lamps_amber_glow")

    def P(X, Y, d):
        return Vector((X * d, Y * d, -d))

    def depth(X, Y, dmax=0.70, rmax=1.42):
        return min(dmax, rmax / math.sqrt(X * X + Y * Y + 1.0))

    # Oberkante des Armaturenbretts (Silhouette), von links nach rechts
    rim_xy = [(-2.35, -0.26), (-1.95, -0.33), (-1.34, -0.40), (-0.85, -0.52),
              (0.85, -0.52), (1.34, -0.40), (1.95, -0.33), (2.35, -0.26)]
    rim = [P(X, Y, depth(X, Y)) for X, Y in rim_xy]
    low = [Vector((X * 0.33, -0.50, -0.30)) for X, _ in rim_xy]   # Unterkante, liegt unterhalb des Bildes
    seg_cols = [DARK2, BLACK, col("#160a1a"), DARK, col("#160a1a"), BLACK, DARK2]
    up = Vector((0, 1, 0.4))
    surf = []                                                     # Dreiecke der Grundflaeche fuer on_dash()
    for i in range(len(rim) - 1):
        a, b, c, d = rim[i], rim[i + 1], low[i + 1], low[i]
        if i == 3:
            dash.poly([a, b, c, d], seg_cols[i], up)
            surf += [(a, b, c), (a, c, d)]
        else:
            if i < 3:
                dash.poly([a, b, c], seg_cols[i], up)
                dash.poly([a, c, d], seg_cols[i], up)
                surf += [(a, b, c), (a, c, d)]
            else:
                dash.poly([a, b, d], seg_cols[i], up)
                dash.poly([b, c, d], seg_cols[i], up)
                surf += [(a, b, d), (b, c, d)]
        # Leiste auf der Kante
        dash.beam(a, b, 0.014, 0.03, DARK3 if i != 3 else DARK2)

    def on_dash(X, Y, lift):
        """Punkt auf der Grundflaeche in Blickrichtung (X, Y), um lift (< 1) zur Kamera hin angehoben."""
        ray = Vector((X, Y, -1.0))
        for a, b, c in surf:
            nrm = (b - a).cross(c - a)
            den = nrm.dot(ray)
            if abs(den) < 1e-12:
                continue
            t = nrm.dot(a) / den
            hit = ray * t
            if t > 0 and all((q - p).cross(hit - p).dot(nrm) >= -1e-9 for p, q in ((a, b), (b, c), (c, a))):
                return ray * (t * lift)
        raise RuntimeError("Blickrichtung (%.2f, %.2f) trifft das Armaturenbrett nicht" % (X, Y))

    def rect(part, x0, x1, y0, y1, color, lift):
        part.poly([on_dash(x0, y0, lift), on_dash(x1, y0, lift), on_dash(x1, y1, lift), on_dash(x0, y1, lift)], color, up)

    # Instrumententafeln (etwas heller) und Lampen
    rect(dash, -0.30, 0.30, -0.56, -0.76, DARK2, 0.996)
    rect(dash, -0.80, -0.40, -0.565, -0.74, col("#241428"), 0.996)
    rect(dash, 0.40, 0.80, -0.565, -0.74, col("#241428"), 0.996)
    rect(dash, -0.26, 0.26, -0.80, -1.02, col("#201024"), 0.996)
    # kleine Haube in der Mitte der Kante
    dash.poly([P(-0.24, -0.522, 0.698), P(0.24, -0.522, 0.698), P(0.15, -0.495, 0.698), P(-0.15, -0.495, 0.698)], DARK2, (0, 0, 1))

    L = 0.990
    rect(green, -0.22, 0.22, -0.585, -0.600, G_GREEN, L)                    # Lichtleiste Mitte
    for i, x in enumerate((-0.20, -0.10, 0.0, 0.10, 0.20)):                  # Lampenreihe Mitte
        part, c = ((red, G_RED) if i in (1, 4) else (green, G_GREEN))
        rect(part, x - 0.028, x + 0.028, -0.640, -0.685, c, L)
    rect(amber, -0.06, 0.06, -0.715, -0.735, G_YELLOW, L)
    for i, h in enumerate((0.10, 0.07, 0.12, 0.05)):                         # Balkenanzeige links
        x = -0.74 + i * 0.055
        rect(green, x, x + 0.034, -0.72, -0.72 + h, G_GREEN, L)
    rect(red, -0.50, -0.44, -0.59, -0.625, G_RED, L)
    # Rundinstrument links (Ring), Mittelpunkt (-0.47, -0.685)
    n = 10
    for i in range(n):
        a0, a1 = math.tau * i / n, math.tau * (i + 1) / n
        cx, cy, r0, r1 = -0.485, -0.685, 0.026, 0.040
        green.poly([on_dash(cx + math.cos(a) * r, cy + math.sin(a) * r, L) for a, r in ((a0, r0), (a0, r1), (a1, r1), (a1, r0))], G_GREEN, up)
    for i, x in enumerate((0.45, 0.53, 0.61)):                               # Lampen rechts
        part, c = ((amber, G_YELLOW) if i == 2 else (green, G_GREEN))
        rect(part, x, x + 0.05, -0.595, -0.63, c, L)
    rect(red, 0.45, 0.72, -0.665, -0.680, G_RED, L)
    rect(green, 0.45, 0.62, -0.705, -0.720, G_GREEN, L)
    rect(green, -0.20, -0.04, -0.84, -0.87, G_GREEN, L)                     # untere Reihe (nur bei weitem FOV sichtbar)
    rect(red, 0.04, 0.20, -0.84, -0.87, G_RED, L)
    # Lampen auf den seitlichen Keilen
    for sx in (-1, 1):
        for X, c, part in ((0.97, G_GREEN, green), (1.07, G_GREEN, green), (1.17, G_RED, red)):
            xa, xb = sorted((sx * X, sx * (X + 0.06)))
            rect(part, xa, xb, -0.585, -0.62, c, L)
        xa, xb = sorted((sx * 0.97, sx * 1.23))
        rect(dash, xa - 0.03, xb + 0.03, -0.565, -0.64, col("#241428"), 0.996)
    return [dash, green, red, amber]


def build_target_tower():
    """Zielturm: zwei Gittermasten ausserhalb der Bahn, Quertraeger, schwenkbare Zieltafel."""
    tower = Part("Tower")
    lamps = Part("Tower_lamps_glow", parent=tower)
    panel = Part("Panel", pivot=(0, 8.5, 0))
    star = Part("Panel_star_glow", pivot=(0, 8.5, 0), parent=panel)

    leg_w, leg_d = 0.5, 0.7
    # Mittellinien der Holme (rechte Seite): innerer und aeusserer Holm, je Fuss -> Knick -> Spitze
    inner = [(12.9, -8.0), (12.9, 7.2), (9.0, 13.2)]
    outer = [(15.2, -8.0), (14.3, 7.2), (10.3, 14.4)]

    def at(line, seg, t):
        a, b = line[seg], line[seg + 1]
        return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)

    for sx in (-1, 1):
        def p3(p, z=0.0):
            return (sx * p[0], p[1], z)
        for line in (inner, outer):
            for s in (0, 1):
                tower.beam(p3(line[s]), p3(line[s + 1]), leg_w, leg_d, DARK if s == 0 else DARK2)
        # Diagonalen (Zickzack) und Sprossen; Sprossen als Farbakzente
        lv = [0.0, 0.25, 0.5, 0.75, 1.0]
        for i in range(4):
            a = at(inner if i % 2 == 0 else outer, 0, lv[i])
            b = at(outer if i % 2 == 0 else inner, 0, lv[i + 1])
            tower.beam(p3(a), p3(b), 0.28, 0.4, BLACK)
        tower.beam(p3(at(inner, 0, 0.5)), p3(at(outer, 0, 0.5)), 0.4, 0.8, PINK)
        tower.beam(p3(at(inner, 0, 1.0)), p3(at(outer, 0, 1.0)), 0.45, 0.9, CREAM)
        tower.beam(p3(at(inner, 1, 0.0)), p3(at(outer, 1, 0.5)), 0.28, 0.4, BLACK)
        tower.beam(p3(at(outer, 1, 0.5)), p3(at(inner, 1, 1.0)), 0.28, 0.4, BLACK)
        tower.beam(p3(at(inner, 1, 1.0)), p3(at(outer, 1, 1.0)), 0.4, 0.8, PINK)
        # Lampen an Knick und Spitze
        lamps.box(p3((14.75, 7.2), 0.5), (0.5, 0.5, 0.4), G_RED)
        lamps.box(p3((10.3, 14.9), 0.0), (0.45, 0.6, 0.45), G_YELLOW)

    # Quertraeger auf 12.5 m und Obergurt mit Fachwerk
    x_beam = at(inner, 1, (12.5 - 7.2) / 6.0)[0]
    tower.box((0, 12.5, 0), (2 * x_beam + 0.3, 0.6, 0.6), DARK2, {"+z": MAUVE_D, "-z": MAUVE_D})
    tower.box((0, 13.5, 0), (2 * 9.0, 0.35, 0.45), DARK)
    xs = [-8.4, -4.2, 0.0, 4.2, 8.4]
    for i in range(4):
        y0, y1 = (12.5, 13.5) if i % 2 == 0 else (13.5, 12.5)
        tower.beam((xs[i], y0, 0), (xs[i + 1], y1, 0), 0.22, 0.3, BLACK)
    # Aufhaengung der Tafel (bleibt stehen, wenn die Tafel zerstoert ist)
    for sx in (-1, 1):
        tower.box((sx * 1.7, 11.85, 0), (0.3, 0.9, 0.3), BLACK)
    lamps.box((0, 13.95, 0.1), (0.9, 0.35, 0.4), G_GREEN)

    # Zieltafel: Rahmen (dunkel), cremefarbener Rand, rote Flaeche mit ausgespartem Stern.
    # Die Vorderseite ist lueckenlos gekachelt, damit auf grosse Entfernung nichts flimmert.
    cy, zf, zb = 8.5, 0.22, -0.22

    def sq8(h, z):
        return [(-h, cy - h, z), (0, cy - h, z), (h, cy - h, z), (h, cy, z), (h, cy + h, z), (0, cy + h, z), (-h, cy + h, z), (-h, cy, z)]
    panel.prism([(-2.3, cy - 2.3), (2.3, cy - 2.3), (2.3, cy + 2.3), (-2.3, cy + 2.3)], "z", zb, zf, DARK, cap0=RED_D, cap1=None)
    F = (0, 0, 1)
    panel.ring_fill(sq8(2.3, zf), sq8(2.12, zf), DARK2, F, center=(0, cy, zf))
    panel.ring_fill(sq8(2.12, zf), sq8(1.95, zf), CREAM, F, center=(0, cy, zf))
    star_pts = []
    for i in range(10):
        a = math.radians(90 + i * 36)
        r = 1.72 if i % 2 == 0 else 0.70
        star_pts.append((math.cos(a) * r, cy + math.sin(a) * r, zf))
    panel.ring_fill(sq8(1.95, zf), star_pts, RED, F, center=(0, cy, zf))
    star.fan((0, cy, zf), star_pts, G_YELLOW, F)
    # Haken oben an der Tafel
    for sx in (-1, 1):
        panel.box((sx * 1.7, 11.1, 0), (0.18, 0.6, 0.18), DARK2)
    return [tower, lamps, panel, star]


def build_turret():
    """Geschuetzturm: Sockel (Base) und drehbarer Kopf (Head, Drehpunkt (0, 2, 0)). Rohr zeigt nach -z."""
    base = Part("Base")
    head = Part("Head", pivot=(0, 2.0, 0))
    sensor = Part("Head_sensor_glow", pivot=(0, 2.0, 0), parent=head)

    # Sockelplatte mit umlaufenden Warnstreifen
    h, t = 1.7, 0.5
    base.poly([(-h, t, -h), (h, t, -h), (h, t, h), (-h, t, h)], DARK2, (0, 1, 0))
    base.poly([(-h, 0, -h), (h, 0, -h), (h, 0, h), (-h, 0, h)], BLACK, (0, -1, 0))
    for a, b, f in (((-h, 0, h), (h, 0, h), (0, 0, 1)), ((h, 0, -h), (-h, 0, -h), (0, 0, -1)),
                    ((h, 0, h), (h, 0, -h), (1, 0, 0)), ((-h, 0, -h), (-h, 0, h), (-1, 0, 0))):
        base.stripes(a, b, (0, t, 0), 6, HAZ_Y, HAZ_K, f, slant=0.9)
    base.frustum(t, 1.5, 1.2, 1.0, DARK, {"+z": PURPLE, "-z": PURPLE, "+y": DARK2})
    base.cyl((0, 1.2, 0), (0, 1.4, 0), 0.85, 8, BLACK, cap1=DARK3)

    py = 2.0   # Drehpunkt; Kopf-Koordinaten unten sind relativ dazu
    head.cyl((0, 1.4, 0), (0, 1.68, 0), 0.6, 8, DARK2)
    prof = [(-1.2, -0.15), (-0.9, 0.45), (0.3, 0.75), (1.1, 0.5), (1.1, -0.35), (-0.8, -0.35)]   # (z, y)
    head.prism([(z, py + y) for z, y in prof], "x", -1.1, 1.1, MAGENTA, cap0=PINK, cap1=PINK,
               side_colors=[MAGENTA, PINK, PINK_L, MAUVE_D, DARK2, DARK])
    head.box((0, py + 0.08, -1.2), (1.5, 0.46, 0.36), DARK2)                 # Blende
    head.box((0, py + 0.55, 0.85), (1.2, 0.22, 0.5), CREAM)                 # Kennstreifen hinten
    for sx in (-1, 1):
        x = sx * 0.42
        head.cyl((x, py + 0.08, -1.0), (x, py + 0.08, -3.55), 0.15, 6, BLACK)
        head.box((x, py + 0.08, -3.6), (0.44, 0.44, 0.4), BLACK, {"-z": DARK3})
        head.box((x, py + 0.08, -1.75), (0.4, 0.4, 0.5), DARK3)
    sensor.box((0, py + 0.60, -0.42), (0.6, 0.2, 0.32), G_RED)
    return [base, head, sensor]


def gate_outline():
    """Innenumriss des Tors (x, y), gegen den Uhrzeigersinn, und der um die Rahmenstaerke versetzte Aussenumriss."""
    right = [(11.6, -3.0), (15.4, 2.2), (15.8, 9.4), (12.8, 13.6)]
    inner = right + [(-x, y) for x, y in reversed(right)]
    outer = offset_polyline(inner, 2.3, True, (0, 5))
    return inner, outer


def build_gate():
    """Sechseckiges Tor. Freie Oeffnung enthaelt x -12.6..12.6, y -0.5..13.0. Rahmen 3 m tief."""
    gate = Part("Gate")
    emblem = Part("Emblem_glow")
    inner, outer = gate_outline()
    zf, zb = 1.5, -1.5
    n = len(inner)
    # Glieder: 0 Schraege unten rechts, 1 Seite rechts, 2 Schraege oben rechts, 3 Oberbalken, 4..6 links, 7 Unterbalken
    plate = {0: MAUVE, 1: PINK, 2: PINK_L, 3: MAUVE, 4: PINK_L, 5: PINK, 6: MAUVE, 7: MAUVE_D}
    for i in range(n):
        member_block(gate, inner, outer, i, 0, 1, 0, 1, zb, zf, DARK, cap0=DARK2, cap1=DARK2)
        # aufgesetzte Panzerplatten vorn und hinten
        s0, s1 = (0.30, 0.86) if i in (1, 3, 5) else (0.14, 0.86)
        member_block(gate, inner, outer, i, 0.07, 0.93, s0, s1, zf, zf + 0.3, plate[i], cap0=None)
        member_block(gate, inner, outer, i, 0.07, 0.93, s0, s1, zb - 0.3, zb, MAUVE_D if i != 7 else DARK2, cap1=None)
    # Warnstreifen an der Innenkante von Seiten und Oberbalken (vorn), als eigene erhabene Leiste
    for i, cnt in ((1, 7), (5, 7), (3, 22)):
        a0, a1 = member_pt(inner, outer, i, 0.07, 0.0), member_pt(inner, outer, i, 0.93, 0.0)
        b0 = member_pt(inner, outer, i, 0.07, 0.24)
        z = zf + 0.25
        member_block(gate, inner, outer, i, 0.07, 0.93, 0.0, 0.24, zf, z, HAZ_K, cap0=None, cap1=None)
        gate.stripes((a0[0], a0[1], z), (a1[0], a1[1], z), (b0[0] - a0[0], b0[1] - a0[1], 0), cnt, HAZ_Y, HAZ_K, (0, 0, 1), slant=0.8)
    # Schulterbloecke an den oberen Schraegen und Fuesse an den unteren
    for i in (2, 4):
        member_block(gate, inner, outer, i, 0.30, 0.70, 0.55, 1.22, zb - 0.4, zf + 0.6, MAGENTA, cap0=MAUVE_D, cap1=PINK)
    for i in (0, 6):
        member_block(gate, inner, outer, i, 0.36, 0.64, 0.6, 1.25, zb - 0.3, zf + 0.5, PURPLE, cap1=MAUVE)
    # Emblem oben in der Mitte: Gehaeuse (dunkel) und leuchtende Ringe mit Keil
    ec = (0.0, 15.35)
    ze = zf + 0.7
    gate.cyl((ec[0], ec[1], zb - 0.2), (ec[0], ec[1], ze), 2.1, 20, DARK, cap0=DARK2, cap1=None, phase=0.0)
    gate.disc((ec[0], ec[1], ze), 1.85, 2.1, 20, DARK3)
    wedge = (14, 17)          # Segmente des Keils (unten rechts)
    for r0, r1, c in ((1.42, 1.85, G_CREAM), (0.98, 1.42, G_RED), (0.52, 0.98, G_YELLOW)):
        emblem.disc((ec[0], ec[1], ze), r0, r1, 20, c, seg0=0, seg1=wedge[0])
        emblem.disc((ec[0], ec[1], ze), r0, r1, 20, c, seg0=wedge[1], seg1=20)
        emblem.disc((ec[0], ec[1], ze), r0, r1, 20, G_MAGENTA, seg0=wedge[0], seg1=wedge[1])
    emblem.disc((ec[0], ec[1], ze), 0.0, 0.52, 20, G_PURPLE)
    return [gate, emblem]


def build_crate():
    """Taumelnde Kiste, Ursprung in der Mitte."""
    crate = Part("Crate")
    s, b = 1.3, 0.3
    for axis in range(3):                                   # 12 Kantenbalken
        for u in (-1, 1):
            for v in (-1, 1):
                c = [0.0, 0.0, 0.0]
                size = [b, b, b]
                size[axis] = 2 * s if axis != 1 else 2 * (s - b)      # senkrechte Balken kuerzer: keine deckungsgleichen Flaechen in anderer Farbe
                c[(axis + 1) % 3] = u * (s - b / 2)
                c[(axis + 2) % 3] = v * (s - b / 2)
                crate.box(c, size, DARK if axis != 1 else DARK2)
    i = s - b + 0.05
    crate.box((0, 0, 0), (2 * i, 2 * i, 2 * i), RED, {"+y": CREAM, "-y": CREAM, "+x": RED, "-x": RED_D, "+z": RED, "-z": RED_D})
    # flache Pyramiden auf jeder Seite: gut lesbar beim Drehen
    studs = {(1, 0, 0): CREAM, (-1, 0, 0): CREAM, (0, 0, 1): HAZ_Y, (0, 0, -1): HAZ_Y, (0, 1, 0): RED, (0, -1, 0): MAGENTA}
    for nrm, color in studs.items():
        ex, ey, f = _basis(nrm)
        c = f * i
        ring = [c + ex * 0.72, c + ey * 0.72, c - ex * 0.72, c - ey * 0.72]
        apex = f * (s - 0.02)
        for k in range(4):
            a, bb = ring[k], ring[(k + 1) % 4]
            crate.poly([a, bb, apex], color, (a + bb + apex) / 3 - c + f * 0.3)
    return [crate]


def build_billboard():
    """Werbetafel 16 x 8 m auf zwei Pfosten, Unterkante 7 m ueber dem Ursprung. Eigene abstrakte Grafik."""
    board = Part("Board")
    art = Part("Art_glow")
    for sx in (-1, 1):
        board.box((sx * 5.0, -2.25, -0.2), (0.8, 19.5, 0.8), DARK, {"+z": DARK2})
        board.beam((sx * 5.0, 7.0, -0.6), (sx * 5.0, 2.5, -2.6), 0.4, 0.4, BLACK)
        board.box((sx * 5.0, 2.3, -2.6), (0.6, 0.6, 0.6), DARK2)
    board.beam((-5.0, -1.0, -0.2), (5.0, 5.5, -0.2), 0.35, 0.35, BLACK)
    board.beam((5.0, -1.0, -0.2), (-5.0, 5.5, -0.2), 0.35, 0.35, BLACK)
    board.box((0, 11.0, 0), (16.0, 8.0, 0.6), DARK, {"-z": DARK2, "+y": DARK3})
    board.box((0, 11.0, 0.42), (15.4, 7.4, 0.26), BLACK, {"-z": None, "+z": None})
    board.box((0, 15.3, 0.1), (6.0, 0.6, 0.5), PURPLE)
    for x in (-7.0, 7.0):                                    # Positionslampen oben (Teil der Tafel, nicht leuchtend)
        board.box((x, 15.2, 0), (0.5, 0.4, 0.5), MAGENTA)

    F = (0, 0, 1)
    z0, z1 = 0.55, 0.80            # Hintergrund und erhabene Formen (Abstand gegen Z-Fighting)
    x0, x1, y0, y1 = -7.7, 7.7, 7.3, 14.7
    # Hintergrund: zwei Farbfelder, schraeg geteilt, lueckenlos
    art.poly([(x0, y0, z0), (1.5, y0, z0), (-1.5, y1, z0), (x0, y1, z0)], G_MAGENTA, F)
    art.poly([(1.5, y0, z0), (x1, y0, z0), (x1, y1, z0), (-1.5, y1, z0)], G_PURPLE, F)
    # Sonne aus Ringen (links)
    sc = (-4.3, 11.2, z1)
    art.disc(sc, 2.15, 2.9, 18, G_YELLOW)
    art.disc(sc, 1.25, 1.8, 18, G_ORANGE)
    art.disc(sc, 0.0, 0.85, 18, G_CREAM)
    # drei Pfeilwinkel nach rechts
    for i, c in enumerate((G_CREAM, G_YELLOW, G_ORANGE)):
        x = 0.4 + i * 2.0
        art.poly([(x, 9.0, z1), (x + 0.9, 9.0, z1), (x + 2.2, 11.2, z1), (x + 1.3, 11.2, z1)], c, F)
        art.poly([(x + 1.3, 11.2, z1), (x + 2.2, 11.2, z1), (x + 0.9, 13.4, z1), (x, 13.4, z1)], c, F)
    # Zickzackband oben rechts
    zz = [(1.2 + i * 0.9, 14.25 if i % 2 == 0 else 13.75) for i in range(8)]
    for a, b in zip(zz, zz[1:]):
        art.poly([(a[0], a[1], z1), (b[0], b[1], z1), (b[0], b[1] + 0.28, z1), (a[0], a[1] + 0.28, z1)], G_CYAN, F)
    # Kaestchenreihe unten (abstrakte Zeichen, keine Schrift)
    for i in range(9):
        x = 0.6 + i * 0.78
        hgt = (0.9, 0.5, 0.9, 0.3, 0.7, 0.9, 0.4, 0.9, 0.6)[i]
        art.poly([(x, 7.65, z1), (x + 0.5, 7.65, z1), (x + 0.5, 7.65 + hgt, z1), (x, 7.65 + hgt, z1)], G_GREEN if i % 3 else G_CREAM, F)
    # Warnstreifen-Ecke unten links
    art.stripes((x0, y0, z1), (-5.0, y0, z1), (0, 0.6, 0), 5, G_YELLOW, glow("#140a14"), F, slant=0.8)
    return [board, art]


def build_dome():
    """Kuppel, Radius 60 m, Ursprung in der Mitte des Grundkreises. Dunkle Grundschale plus hellere Platten."""
    dome = Part("Dome")
    rnd = random.Random(7)
    R, RB = 60.0, 58.4
    seam = col("#24100c")
    browns = [col(h) for h in ("#8a4a2a", "#a85a2c", "#c8702e", "#6e3a24", "#b06438", "#d08a40", "#96502a", "#7c4226")]

    def sp(r, az, el):
        return Vector((r * math.cos(el) * math.sin(az), r * math.sin(el), r * math.cos(el) * math.cos(az)))

    # Grundschale (Fugenfarbe)
    els = [math.radians(e) for e in (0, 14, 28, 42, 56, 70, 82)]
    nb = 18
    for k in range(len(els) - 1):
        for i in range(nb):
            a0, a1 = math.tau * i / nb, math.tau * (i + 1) / nb
            q = [sp(RB, a0, els[k]), sp(RB, a1, els[k]), sp(RB, a1, els[k + 1]), sp(RB, a0, els[k + 1])]
            dome.poly(q, seam, q[0] + q[2])
    dome.fan(sp(RB + 0.6, 0, math.pi / 2), [sp(RB, math.tau * i / nb, els[-1]) for i in range(nb)], seam, (0, 1, 0))
    # Platten: Reihen mit versetzten Fugen und unterschiedlichen Breiten
    rows = [(0.6, 13.2, 22), (14.8, 27.2, 22), (28.8, 41.2, 18), (42.8, 55.2, 14), (56.8, 69.0, 10), (70.6, 81.0, 6)]
    for r, (e0, e1, cnt) in enumerate(rows):
        e0, e1 = math.radians(e0), math.radians(e1)
        phase = rnd.random()
        gap = math.radians(0.9) / max(math.cos((e0 + e1) / 2), 0.2)
        for i in range(cnt):
            a0 = math.tau * (i + phase) / cnt + gap / 2
            a1 = math.tau * (i + 1 + phase) / cnt - gap / 2
            color = rnd.choice(browns)
            if rnd.random() < 0.3 and r < 4:             # manche Platten waagerecht teilen
                em = (e0 + e1) / 2
                for ea, eb in ((e0, em - math.radians(0.5)), (em + math.radians(0.5), e1)):
                    q = [sp(R, a0, ea), sp(R, a1, ea), sp(R, a1, eb), sp(R, a0, eb)]
                    dome.poly(q, rnd.choice(browns), q[0] + q[2])
            else:
                q = [sp(R, a0, e0), sp(R, a1, e0), sp(R, a1, e1), sp(R, a0, e1)]
                dome.poly(q, color, q[0] + q[2])
    # Kappe
    cap_e = math.radians(82.5)
    dome.fan(sp(R + 0.8, 0, math.pi / 2), [sp(R, math.tau * i / 6, cap_e) for i in range(6)], col("#b06438"), (0, 1, 0))
    return [dome]


def build_tower():
    """Hochhaus im Hintergrund: 20 m Grundflaeche, 130 m hoch, Lichtbaender als _glow."""
    tower = Part("Skyscraper")
    strips = Part("Strips_glow")
    beacon = Part("Beacon_glow")
    c_a, c_b = col("#24122c"), col("#2e1838")
    tower.box((0, 6, 0), (20, 12, 20), DARK, {"+y": DARK3, "+x": DARK2, "-x": DARK2})
    tower.frustum(12, 8.0, 88, 6.5, c_a, {"+x": c_b, "-x": c_b})
    tower.box((0, 53, 0), (15.6, 2.0, 15.6), col("#8a2a5a"))
    tower.box((0, 89.5, 0), (15.0, 3.0, 15.0), col("#5a2c5c"), {"+y": DARK3})
    tower.frustum(91, 5.0, 114, 3.6, c_b, {"+x": c_a, "-x": c_a})
    tower.frustum(114, 3.6, 123, 0.8, col("#3a1c40"))
    tower.box((0, 126.2, 0), (0.5, 6.4, 0.5), BLACK)
    tower.box((0, 124.0, 0), (2.4, 0.3, 0.3), BLACK)
    beacon.box((0, 129.7, 0), (0.9, 0.6, 0.9), G_RED)

    def face_quad(part, side, half_fn, y0, y1, u0, u1, color, off=0.3):
        """Flaeche auf einer der vier Seiten (0 = +z, 1 = +x, 2 = -z, 3 = -x); u = -1..1 quer ueber die Seite."""
        ax = [((1, 0, 0), (0, 0, 1)), ((0, 0, -1), (1, 0, 0)), ((-1, 0, 0), (0, 0, -1)), ((0, 0, 1), (-1, 0, 0))][side]
        t, nrm = V(ax[0]), V(ax[1])
        pts = []
        for y, u in ((y0, u0), (y0, u1), (y1, u1), (y1, u0)):
            h = half_fn(y)
            pts.append(t * (u * h) + nrm * (h + off) + Vector((0, y, 0)))
        part.poly(pts, color, nrm)

    def h1(y):
        return 8.0 + (6.5 - 8.0) * (y - 12) / 76.0

    def h2(y):
        return 5.0 + (3.6 - 5.0) * (y - 91) / 23.0
    for side in range(4):
        for k in range(10):
            y = 18.0 + k * 7.0
            if 50 < y < 56:
                continue
            color = G_PINK if k % 3 == 2 else G_CREAM
            if (k + side) % 2 == 0:
                face_quad(strips, side, h1, y, y + 1.3, -0.78, 0.78, color)
            else:
                face_quad(strips, side, h1, y, y + 1.3, -0.78, -0.12, color)
                face_quad(strips, side, h1, y, y + 1.3, 0.12, 0.78, color)
        for k in range(3):
            y = 95.0 + k * 6.0
            face_quad(strips, side, h2, y, y + 1.0, -0.7, 0.7, G_YELLOW if k != 1 else G_PINK)
        for u in (-0.55, 0.25):                                                  # Sockel: senkrechte Lichtschlitze
            face_quad(strips, side, lambda y: 10.0, 2.0, 9.5, u, u + 0.3, G_ORANGE)
    return [tower, strips, beacon]


def arch_outline():
    right = [(15.0, -3.0), (15.0, 7.5), (12.9, 13.4)]
    inner = [(-x, y) for x, y in right] + list(reversed(right))
    outer = offset_polyline(inner, 1.2, False, (0, 5))
    return inner, outer


def build_arch():
    """Schlanker Zierbogen ueber der Bahn: 1.2 m stark, 1.5 m tief."""
    arch = Part("Arch")
    inner, outer = arch_outline()
    for i in range(len(inner) - 1):
        member_block(arch, inner, outer, i, 0, 1, 0.0, 0.36, -0.75, 0.75, DARK)
        member_block(arch, inner, outer, i, 0, 1, 0.36, 0.64, -0.75, 0.75, CREAM, side_colors=[CREAM, DARK, CREAM, DARK])
        member_block(arch, inner, outer, i, 0, 1, 0.64, 1.0, -0.75, 0.75, DARK2)
    for sx in (-1, 1):                                                           # Fuesse
        arch.box((sx * 15.6, -3.3, 0), (1.8, 0.6, 1.9), PURPLE)
    lamps = []
    for name, sx in (("Lamp_L_glow", -1), ("Lamp_R_glow", 1)):
        lamp = Part(name)
        lamp.box((sx * 14.86, 5.6, 0), (0.28, 1.6, 0.9), G_YELLOW)
        lamps.append(lamp)
    return [arch] + lamps


def build_ship():
    """Spielerschiff von aussen (eigener Entwurf): flacher Keil mit zwei Auslegergondeln. Bug zeigt nach -z."""
    ship = Part("Ship")
    ex_l = Part("Exhaust_L_glow")
    ex_r = Part("Exhaust_R_glow")
    under = col("#2a1a2e")
    canopy_c = col("#140c1c")

    def hexsec(z, w, top, bot, mid):
        return [(-w, mid, z), (-w * 0.55, top, z), (w * 0.55, top, z), (w, mid, z), (w * 0.55, bot, z), (-w * 0.55, bot, z)]
    secs = [hexsec(-3.25, 0.10, -0.02, -0.14, -0.08), hexsec(-1.7, 0.50, 0.16, -0.28, -0.06),
            hexsec(0.1, 0.82, 0.38, -0.36, 0.0), hexsec(2.3, 0.80, 0.44, -0.34, 0.04), hexsec(3.0, 0.55, 0.34, -0.22, 0.06)]

    def hull_col(k, side):
        # Seiten: 0 links oben, 1 Deck, 2 rechts oben, 3 rechts unten, 4 Boden, 5 links unten
        if side in (3, 4, 5):
            return under
        if side == 1:
            return CREAM if k in (0, 3) else ORANGE
        return ORANGE if k != 1 else col("#d85c10")
    ship.loft(secs, hull_col, cap0=CREAM, cap1=DARK)

    # Kanzel (dunkel)
    def tri_sec(z, w, h, y0):
        return [(-w, y0, z), (0, y0 + h, z), (w, y0, z)]
    csecs = [tri_sec(-1.55, 0.12, 0.02, 0.15), tri_sec(-0.6, 0.36, 0.30, 0.25), tri_sec(0.5, 0.40, 0.34, 0.36), tri_sec(1.5, 0.2, 0.06, 0.40)]
    ship.loft(csecs, lambda k, s: None if s == 2 else (canopy_c if k != 1 else col("#22142e")))

    for sx, ex in ((-1, ex_l), (1, ex_r)):
        # Gondel: vorn spitz, hinten stumpf
        def psec(z, hw, hh, y):
            cx = sx * 1.68
            return [(cx - hw, y - hh, z), (cx + hw, y - hh, z), (cx + hw, y + hh, z), (cx - hw, y + hh, z)]
        psecs = [psec(-1.3, 0.05, 0.04, -0.06), psec(0.3, 0.30, 0.22, -0.02), psec(2.6, 0.32, 0.26, 0.02), psec(3.25, 0.26, 0.2, 0.04)]

        def pod_col(k, side, sx=sx):
            if side == 0:
                return under
            if side == 2:
                return CREAM if k != 2 else ORANGE
            return CREAM if k == 1 else ORANGE
        ship.loft(psecs, pod_col, cap0=CREAM, cap1=BLACK)
        # Fluegel zwischen Rumpf und Gondel (duenner Keil)
        x_in, x_out = sx * 0.6, sx * 1.45
        wing = [(x_in, -0.02, -0.9), (x_out, -0.04, 0.5), (x_out, -0.04, 2.5), (x_in, 0.02, 2.2)]
        ship.poly(wing, CREAM, (0, 1, 0))
        ship.poly([(x, y - 0.14, z) for x, y, z in wing], under, (0, -1, 0))
        ship.poly([wing[0], wing[1], (wing[1][0], wing[1][1] - 0.14, wing[1][2]), (wing[0][0], wing[0][1] - 0.14, wing[0][2])], ORANGE, (sx * 0.5, 0, -1))
        ship.poly([wing[2], wing[3], (wing[3][0], wing[3][1] - 0.14, wing[3][2]), (wing[2][0], wing[2][1] - 0.14, wing[2][2])], DARK, (0, 0, 1))
        # Orangefarbener Streifen auf dem Fluegel
        ship.poly([(sx * 0.95, 0.04, -0.2), (sx * 1.2, 0.04, 0.2), (sx * 1.2, 0.04, 2.4), (sx * 0.95, 0.04, 2.3)], ORANGE, (0, 1, 0))
        # Seitenleitwerk, nach aussen geneigt
        fin = [(sx * 1.68, 0.26, 1.7), (sx * 1.68, 0.26, 3.1), (sx * 1.95, 0.95, 3.2), (sx * 1.9, 0.95, 2.7)]
        ship.poly(fin, ORANGE, (sx, 0.3, 0))
        ship.poly([(x - sx * 0.06, y, z) for x, y, z in fin], CREAM, (-sx, -0.3, 0))
        # Triebwerksauslass
        ex.disc((sx * 1.68, 0.04, 3.27), 0.0, 0.2, 6, G_CYAN, facing=(0, 0, 1))
        ex.cyl((sx * 1.68, 0.04, 3.05), (sx * 1.68, 0.04, 3.27), 0.24, 6, G_ORANGE, cap0=None, cap1=None, radius1=0.2)
    ship.box((0, 0.1, 3.02), (0.7, 0.3, 0.1), BLACK)
    return [ship, ex_l, ex_r]


MODELS = {
    "cockpit": build_cockpit,
    "target_tower": build_target_tower,
    "turret": build_turret,
    "gate": build_gate,
    "crate": build_crate,
    "billboard": build_billboard,
    "dome": build_dome,
    "tower": build_tower,
    "arch": build_arch,
    "ship": build_ship,
}

# ---------------------------------------------------------------------------------------------
# Blender: Objekte erzeugen, speichern, exportieren
# ---------------------------------------------------------------------------------------------

def to_blender(p):
    """Godot (x, y oben, z nach vorn) -> Blender (x, y nach hinten, z oben)."""
    return (p[0], -p[2], p[1])


def _material():
    """Material, das die Vertex-Farbe anzeigt (nur fuer die Ansicht in Blender; das Spiel ersetzt es)."""
    mat = bpy.data.materials.new("VertexFarbe")
    try:
        mat.use_nodes = True
    except Exception:
        pass
    try:
        nt = mat.node_tree
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        attr = nt.nodes.new("ShaderNodeVertexColor")
        attr.layer_name = "Col"
        if LINEAR_COLORS:
            nt.links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
        else:                          # gespeicherte sRGB-Zahlen fuer die Blender-Ansicht linearisieren
            gam = nt.nodes.new("ShaderNodeGamma")
            gam.inputs["Gamma"].default_value = 2.2
            nt.links.new(attr.outputs["Color"], gam.inputs["Color"])
            nt.links.new(gam.outputs["Color"], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = 1.0
    except Exception as exc:          # Materialknoten sind fuer den Export nicht noetig
        print("  Hinweis: Material ohne Knoten (%s)" % exc)
    return mat


def make_objects(parts):
    mat = _material()
    objs = {}
    for part in parts:
        if not part.faces:
            raise RuntimeError("Part %s ist leer" % part.name)
        mesh = bpy.data.meshes.new(part.name)
        mesh.from_pydata([to_blender(v - part.pivot) for v in part.verts], [], part.faces)
        mesh.update()
        layer = mesh.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        flat = []
        for poly, color in zip(mesh.polygons, part.cols):
            poly.use_smooth = False
            for _ in poly.loop_indices:
                flat.extend((color[0], color[1], color[2], 1.0))
        layer.data.foreach_set("color", flat)
        mesh.color_attributes.active_color = layer
        mesh.color_attributes.render_color_index = 0
        mesh.materials.append(mat)
        obj = bpy.data.objects.new(part.name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        pp = part.parent.pivot if part.parent else Vector((0, 0, 0))
        if part.parent:
            obj.parent = objs[part.parent.name]
        obj.location = to_blender(part.pivot - pp)
        objs[part.name] = obj
    return objs


def build_model(name):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0      # keine .blend1-Sicherungen
    bpy.context.scene.name = name
    parts = [p for p in MODELS[name]() if p.faces]
    make_objects(parts)
    os.makedirs(GLB_DIR, exist_ok=True)
    blend_path = os.path.join(BLEND_DIR, name + ".blend")
    glb_path = os.path.join(GLB_DIR, name + ".glb")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path, compress=True, relative_remap=False)
    bpy.ops.export_scene.gltf(
        filepath=glb_path, export_format="GLB", export_yup=True, export_apply=False,
        export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_active_vertex_color_when_no_material=True,
        export_texcoords=False, export_normals=True, export_materials="EXPORT", export_animations=False,
        export_skins=False, export_morph=False, export_cameras=False, export_lights=False, export_extras=False)
    return glb_path


# ---------------------------------------------------------------------------------------------
# Pruefung der exportierten glb-Dateien
# ---------------------------------------------------------------------------------------------

def read_glb(path):
    """Liest ein glb und liefert je Mesh-Knoten: Name, Weltverschiebung, Dreiecke (n, 3, 3) in Weltkoordinaten, Farben."""
    with open(path, "rb") as fh:
        data = fh.read()
    magic, _, _ = struct.unpack_from("<III", data, 0)
    assert magic == 0x46546C67, "kein glb"
    jlen, _ = struct.unpack_from("<II", data, 12)
    gltf = json.loads(data[20:20 + jlen])
    blen, _ = struct.unpack_from("<II", data, 20 + jlen)
    blob = data[28 + jlen:28 + jlen + blen]
    comp = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}

    def acc(i):
        a = gltf["accessors"][i]
        bv = gltf["bufferViews"][a["bufferView"]]
        dt = np.dtype(comp[a["componentType"]])
        w = width[a["type"]]
        off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        arr = np.frombuffer(blob, dtype=dt, count=a["count"] * w, offset=off).reshape(a["count"], w)
        if a.get("normalized"):
            arr = arr.astype(np.float64) / np.iinfo(dt).max
        return arr
    parent = {}
    for i, node in enumerate(gltf["nodes"]):
        for ch in node.get("children", []):
            parent[ch] = i
    info = {"images": len(gltf.get("images", [])), "textures": len(gltf.get("textures", [])), "nodes": [], "bytes": len(data)}
    for i, node in enumerate(gltf["nodes"]):
        clean = all(k not in node for k in ("rotation", "scale", "matrix"))
        pos = np.zeros(3)
        j = i
        while j is not None:
            pos = pos + np.array(gltf["nodes"][j].get("translation", [0, 0, 0]), dtype=float)
            j = parent.get(j)
        entry = {"name": node["name"], "local": node.get("translation", [0, 0, 0]), "world": pos, "clean": clean,
                 "parent": gltf["nodes"][parent[i]]["name"] if i in parent else None, "tris": np.zeros((0, 3, 3)),
                 "has_color": True, "colors": np.zeros((0, 3)), "normal_ok": True}
        if "mesh" in node:
            tris, cols = [], []
            for prim in gltf["meshes"][node["mesh"]]["primitives"]:
                at = prim["attributes"]
                p = acc(at["POSITION"]).astype(float) + pos
                idx = acc(prim["indices"]).reshape(-1, 3) if "indices" in prim else np.arange(len(p)).reshape(-1, 3)
                tris.append(p[idx])
                if "COLOR_0" not in at:
                    entry["has_color"] = False
                else:
                    cols.append(acc(at["COLOR_0"])[:, :3].astype(float))
                if "NORMAL" in at:
                    nrm = acc(at["NORMAL"]).astype(float)[idx[:, 0]]
                    t = p[idx]
                    geo = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])
                    if np.any(np.einsum("ij,ij->i", geo, nrm) < -1e-9):
                        entry["normal_ok"] = False
                else:
                    entry["normal_ok"] = False
            entry["tris"] = np.concatenate(tris)
            if cols:
                entry["colors"] = np.concatenate(cols)
        info["nodes"].append(entry)
    return info


def _samples(tris, n=10):
    """Punkte auf allen Dreiecken (baryzentrisches Raster) fuer Freiraumpruefungen."""
    ws = [(i / n, j / n, 1 - i / n - j / n) for i in range(n + 1) for j in range(n + 1 - i)]
    w = np.array(ws)
    return np.einsum("sk,tkc->tsc", w, tris).reshape(-1, 3)


def _free(info, pred, skip=()):
    """Zaehlt Abtastpunkte der Geometrie innerhalb einer Zone (pred liefert Bool-Maske)."""
    count = 0
    for node in info["nodes"]:
        if len(node["tris"]) == 0 or any(node["name"].lower().startswith(s) for s in skip):
            continue
        pts = _samples(node["tris"])
        count += int(np.sum(pred(pts)))
    return count


def _node(info, name):
    return next(n for n in info["nodes"] if n["name"] == name)


def _all_tris(info, prefix=None):
    sel = [n["tris"] for n in info["nodes"] if len(n["tris"]) and (prefix is None or n["name"].lower().startswith(prefix))]
    return np.concatenate(sel)


def _fmt(v):
    return "(" + ", ".join("%.2f" % x for x in v) + ")"


def checks(name, info):
    """Modellspezifische Pruefungen. Liefert Liste (Text, ok)."""
    out = []

    def add(text, ok):
        out.append((text, bool(ok)))

    def pivot(node, want):
        w = _node(info, node)["world"]
        add("Drehpunkt %s = %s (soll %s)" % (node, _fmt(w), _fmt(want)), np.allclose(w, want, atol=1e-4))
    e = 0.02     # Rand, damit Punkte genau auf der Grenze nicht zaehlen
    if name == "cockpit":
        t = _all_tris(info).reshape(-1, 3)
        d = np.linalg.norm(t, axis=1)
        add("Abstand zur Kamera %.3f .. %.3f m (soll 0.3 .. 1.5)" % (d.min(), d.max()), d.min() >= 0.3 and d.max() <= 1.5)
        pts = _samples(_all_tris(info), 14)
        pts = pts[pts[:, 2] < -0.08]
        for fov in (74, 94):
            th = math.tan(math.radians(fov / 2))
            nx = pts[:, 0] / -pts[:, 2] / (th * 16 / 9)
            ny = pts[:, 1] / -pts[:, 2] / th
            vis = (np.abs(nx) <= 1) & (np.abs(ny) <= 1)
            mid = vis & (np.abs(nx) < 0.5)
            top_mid = (ny[mid].max() + 1) / 2 * 100
            top_all = (ny[vis].max() + 1) / 2 * 100
            add("FOV %d: Oberkante Mitte bei %.1f %% der Bildhoehe, hoechster Punkt (Bildrand) %.1f %%" % (fov, top_mid, top_all), top_mid < 28)
    elif name == "target_tower":
        pivot("Panel", (0, 8.5, 0))
        add("Panel_star_glow ist Kind von Panel", _node(info, "Panel_star_glow")["parent"] == "Panel")
        cnt = _free(info, lambda p: (np.abs(p[:, 0]) < 12.4 - e) & (p[:, 1] < 7.0 - e), skip=("panel",))
        add("frei unter 7 m zwischen x -12.4..12.4 (ohne Tafel): %d Punkte in der Zone" % cnt, cnt == 0)
        pt = _all_tris(info, "panel").reshape(-1, 3)
        add("Tafelbreite %.2f m, Vorderseite z = %.2f" % (pt[:, 0].max() - pt[:, 0].min(), pt[:, 2].max()), abs(pt[:, 0].max() - pt[:, 0].min() - 4.6) < 0.01)
        tw = _all_tris(info, "tower").reshape(-1, 3)
        base = tw[np.abs(tw[:, 1]) < 9.0]
        add("Masten: x-Bereich %.2f .. %.2f" % (np.abs(base[:, 0]).min(), np.abs(base[:, 0]).max()), True)
        # Flaechenprobe: rote Flaeche + Stern + Raender = Quadrat 4.6 x 4.6
        front = [t for n in info["nodes"] if n["name"].startswith("Panel") for t in n["tris"] if np.all(np.abs(t[:, 2] - 0.22) < 1e-4)]
        area = sum(np.linalg.norm(np.cross(t[1] - t[0], t[2] - t[0])) / 2 for t in front)
        add("Tafel-Vorderseite lueckenlos: Flaeche %.3f (soll %.3f)" % (area, 4.6 * 4.6), abs(area - 4.6 * 4.6) < 1e-3)
    elif name == "turret":
        pivot("Head", (0, 2.0, 0))
        add("Head_sensor_glow ist Kind von Head", _node(info, "Head_sensor_glow")["parent"] == "Head")
        b = _node(info, "Base")["tris"].reshape(-1, 3)
        add("Base: Grundflaeche %.2f x %.2f, Oberkante %.2f" % (np.ptp(b[:, 0]), np.ptp(b[:, 2]), b[:, 1].max()),
            abs(np.ptp(b[:, 0]) - 3.4) < 0.01 and abs(b[:, 1].max() - 1.4) < 0.01)
        h = _node(info, "Head")["tris"].reshape(-1, 3)
        add("Head: Breite %.2f, Rohr reicht bis z = %.2f (zeigt nach -z), hinten z = %.2f" % (np.ptp(h[:, 0]), h[:, 2].min(), h[:, 2].max()),
            h[:, 2].min() < -3.0 and h[:, 2].max() < 1.5)
    elif name == "gate":
        cnt = _free(info, lambda p: (np.abs(p[:, 0]) < 12.6 + e) & (p[:, 1] > -0.5 - e) & (p[:, 1] < 13.0 + e))
        add("Oeffnung x -12.6..12.6, y -0.5..13.0 frei: %d Punkte in der Zone" % cnt, cnt == 0)
        g = _node(info, "Gate")["tris"].reshape(-1, 3)
        add("Rahmentiefe (ohne Aufbauten) z %.2f .. %.2f, tiefster Punkt y = %.2f" % (g[:, 2].min(), g[:, 2].max(), g[:, 1].min()), True)
        em = _node(info, "Emblem_glow")["tris"].reshape(-1, 3)
        add("Emblem: Mitte %s, Durchmesser %.2f" % (_fmt((em.min(0) + em.max(0)) / 2), np.ptp(em[:, 0])), em[:, 1].min() > 13.0)
    elif name == "crate":
        t = _all_tris(info).reshape(-1, 3)
        add("Mitte im Ursprung, Kantenlaenge %.2f" % np.ptp(t[:, 0]), np.allclose(t.min(0), -t.max(0), atol=1e-4))
    elif name == "billboard":
        b = _node(info, "Board")["tris"].reshape(-1, 3)
        plate = b[(b[:, 1] > 6.99) & (b[:, 1] < 15.01) & (np.abs(b[:, 2]) < 0.31)]
        add("Tafel %.2f x %.2f m, Unterkante y = %.2f" % (np.ptp(plate[:, 0]), np.ptp(plate[:, 1]), plate[:, 1].min()),
            abs(np.ptp(plate[:, 0]) - 16) < 0.01 and abs(plate[:, 1].min() - 7) < 0.01)
        a = _node(info, "Art_glow")["tris"].reshape(-1, 3)
        add("Art_glow vor der Tafel: z %.2f .. %.2f" % (a[:, 2].min(), a[:, 2].max()), a[:, 2].min() > 0.3)
    elif name == "dome":
        t = _all_tris(info).reshape(-1, 3)
        r = np.linalg.norm(t, axis=1)
        add("Radius max %.2f, Unterkante y = %.2f" % (r.max(), t[:, 1].min()), abs(t[:, 1].min()) < 1.0 and 59.5 < r.max() < 61.5)
    elif name == "tower":
        t = _all_tris(info).reshape(-1, 3)
        add("Grundflaeche %.1f x %.1f (mit Lichtschlitzen), Hoehe %.1f" % (np.ptp(t[:, 0]), np.ptp(t[:, 2]), t[:, 1].max()),
            abs(t[:, 1].max() - 130) < 0.01 and abs(t[:, 1].min()) < 1e-6)
    elif name == "arch":
        cnt = _free(info, lambda p: (np.abs(p[:, 0]) < 12.6 + e) & (p[:, 1] < 13.0 + e))
        add("frei bis x +-12.6 und y 13.0: %d Punkte in der Zone" % cnt, cnt == 0)
        t = _node(info, "Arch")["tris"].reshape(-1, 3)
        add("Tiefe entlang der Bahn %.2f m" % np.ptp(t[np.abs(t[:, 1]) > 0][:, 2].clip(-0.75, 0.75)), True)
    elif name == "ship":
        t = _all_tris(info).reshape(-1, 3)
        add("Laenge %.2f, Breite %.2f, Bug bei z = %.2f" % (np.ptp(t[:, 2]), np.ptp(t[:, 0]), t[:, 2].min()),
            abs(np.ptp(t[:, 2]) - 6.5) < 0.1 and abs(np.ptp(t[:, 0]) - 4.0) < 0.15)
        hull = _node(info, "Ship")["tris"].reshape(-1, 3)
        nose = hull[hull[:, 2] < -3.0]
        add("Bug schmal: Breite bei z < -3 ist %.2f m" % np.ptp(nose[:, 0]), np.ptp(nose[:, 0]) < 0.5)
    return out


def verify(names):
    ok_all = True
    rows = []
    for name in names:
        path = os.path.join(GLB_DIR, name + ".glb")
        info = read_glb(path)
        tris = sum(len(n["tris"]) for n in info["nodes"])
        allp = _all_tris(info).reshape(-1, 3)
        problems = []
        if info["images"] or info["textures"]:
            problems.append("enthaelt Texturen")
        for n in info["nodes"]:
            if len(n["tris"]) and not n["has_color"]:
                problems.append("%s ohne COLOR_0" % n["name"])
            if not n["clean"]:
                problems.append("%s mit Rotation/Skalierung" % n["name"])
            if len(n["tris"]) and not n["normal_ok"]:
                problems.append("%s: Normalen passen nicht zur Flaechenrichtung" % n["name"])
        rows.append((name, tris, allp.min(0), allp.max(0), info, problems))
    print()
    print("%-13s %5s  %-26s %-26s %7s" % ("Modell", "Tris", "min (x, y, z)", "max (x, y, z)", "kB"))
    for name, tris, mn, mx, info, problems in rows:
        print("%-13s %5d  %-26s %-26s %7.1f" % (name, tris, _fmt(mn), _fmt(mx), info["bytes"] / 1024))
    for name, tris, mn, mx, info, problems in rows:
        print()
        print("[%s]" % name)
        for n in info["nodes"]:
            if len(n["tris"]):
                p = n["tris"].reshape(-1, 3)
                c = n["colors"]
                print("  %-18s Tris %4d  Ursprung %-22s Box %s .. %s  Farbe max %.2f%s" % (
                    n["name"], len(n["tris"]), _fmt(n["world"]), _fmt(p.min(0)), _fmt(p.max(0)), c.max() if len(c) else -1,
                    "  (Kind von %s)" % n["parent"] if n["parent"] else ""))
        for text, ok in checks(name, info):
            print("  %s %s" % ("OK    " if ok else "FEHLER", text))
            ok_all &= ok
        for p in problems:
            print("  FEHLER %s" % p)
            ok_all = False
    print()
    print("Pruefung: %s" % ("alles in Ordnung" if ok_all else "ES GIBT FEHLER"))
    return ok_all


def main():
    argv = sys.argv[1:]
    if "--" in argv:                       # Aufruf ueber blender --python ... -- <Optionen>
        argv = argv[argv.index("--") + 1:]
    elif os.path.basename(sys.argv[0]).lower().startswith("blender"):
        argv = []
    ap = argparse.ArgumentParser(description="Baut die Modelle fuer Hackers Wipeout.")
    ap.add_argument("--only", default="", help="nur diese Modelle bauen (Namen mit Komma getrennt)")
    ap.add_argument("--check", action="store_true", help="nichts bauen, nur vorhandene glb-Dateien pruefen")
    args = ap.parse_args(argv)
    names = [n.strip() for n in args.only.split(",") if n.strip()] or list(MODELS)
    for n in names:
        if n not in MODELS:
            sys.exit("Unbekanntes Modell: %s (bekannt: %s)" % (n, ", ".join(MODELS)))
    if not args.check:
        for n in names:
            print("== %s" % n)
            build_model(n)
    if not verify(names):
        sys.exit(1)


if __name__ == "__main__":
    main()

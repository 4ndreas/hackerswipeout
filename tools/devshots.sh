#!/bin/bash
# Testlauf mit Autopilot und Bildern. Aufruf: tools/devshots.sh AUSGABEORDNER [Start-Strecke] [Sekunden] [weitere Schalter]
# Braucht GODOT (Pfad zur Godot-Binary) und unter Linux ohne Bildschirm xvfb-run.
OUT=${1:-/tmp/shots}; START=${2:-0}; SECS=${3:-12}; shift 3
GODOT=${GODOT:-godot}
HERE="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$OUT"; rm -f "$OUT"/shot_*.png
ARGS="--autoplay --shots=$OUT --quit-after=$SECS"
[ "$START" != "0" ] && ARGS="$ARGS --start-s=$START"
xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --path "$HERE/game" --rendering-driver opengl3 -- $ARGS "$@" 2>&1 | grep -E "DEV|SCRIPT ERROR|ERROR: |at: res|WARNING: res" | grep -v -E "alsa|ALSA|audio"
python3 - "$OUT" <<'PY'
import sys, glob
from PIL import Image
d = sys.argv[1]
fs = sorted(glob.glob(d + "/shot_*.png"))
if fs:
    cols = 3
    ims = [Image.open(f).convert("RGB").resize((640, 360)) for f in fs[:12]]
    rows = (len(ims) + cols - 1) // cols
    sheet = Image.new("RGB", (640 * cols, 360 * rows))
    for n, im in enumerate(ims):
        sheet.paste(im, ((n % cols) * 640, (n // cols) * 360))
    sheet.save(d + "/sheet.png")
    print(len(fs), "Bilder ->", d + "/sheet.png")
PY

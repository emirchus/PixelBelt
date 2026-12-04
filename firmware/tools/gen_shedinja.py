#!/usr/bin/env python3
"""Genera src/shedinja.h desde las hojas de sprites de PMDCollab (Pokémon #292).
Uso: gen_shedinja.py <dir con *-Anim.png y AnimData.xml> <salida.h>
Toma la fila 0 (de frente), recorta cada animación a su caja mínima y guarda RGB565.
Transparente = 0xF81F (magenta)."""
import re, sys
from PIL import Image

src, out = sys.argv[1], sys.argv[2]
xml = open(f"{src}/AnimData.xml").read()
size, dur = {}, {}
for m in re.finditer(r"<Anim>(.*?)</Anim>", xml, re.S):
    b = m.group(1)
    n = re.search(r"<Name>(.*?)</Name>", b).group(1)
    w = re.search(r"<FrameWidth>(\d+)", b)
    if not w: continue
    h = re.search(r"<FrameHeight>(\d+)", b).group(1)
    size[n] = (int(w.group(1)), int(h))
    dur[n] = [int(d) for d in re.findall(r"<Duration>(\d+)", b)]

ANIMS = [("idle", "Idle", 0), ("sleep", "Sleep", 0), ("hurt", "Hurt", 0), ("twirl", "Twirl", 0), ("walkr", "Walk", 2), ("walkl", "Walk", 6)]
KEY = 0xF81F
def rgb565(r, g, b): return ((r & 0xF8) << 8) | ((g & 0xFC) << 3) | (b >> 3)

lines = ["// Generado por tools/gen_shedinja.py — sprites de PMDCollab/SpriteCollab (Pokémon #292, Shedinja).",
         "// Fila 0 de cada hoja, RGB565, 0xF81F = transparente. Duración en ticks de 1/60 s.",
         "#pragma once", "#include <Arduino.h>", "#define SPR_KEY 0xF81F", ""]
meta = []
for key, name, row in ANIMS:
    w, h = size[name]; d = dur[name]; n = len(d)
    sheet = Image.open(f"{src}/{name}-Anim.png").convert("RGBA")
    frames = [sheet.crop((i * w, row * h, (i + 1) * w, (row + 1) * h)) for i in range(n)]
    boxes = [f.getchannel("A").point(lambda a: 255 if a > 0 else 0).getbbox() for f in frames]
    boxes = [b for b in boxes if b]
    x0 = min(b[0] for b in boxes); y0 = min(b[1] for b in boxes)
    x1 = max(b[2] for b in boxes); y1 = max(b[3] for b in boxes)
    cw, ch = x1 - x0, y1 - y0
    data = []
    for f in frames:
        c = f.crop((x0, y0, x1, y1)); px = c.load()
        for y in range(ch):
            for x in range(cw):
                r, g, b, a = px[x, y]
                data.append(KEY if a < 128 else (rgb565(r, g, b) if rgb565(r, g, b) != KEY else KEY ^ 1))
    lines.append(f"static const uint16_t SPR_{key.upper()}[] PROGMEM = {{")
    for i in range(0, len(data), 12):
        lines.append("  " + ",".join(f"0x{v:04X}" for v in data[i:i + 12]) + ",")
    lines.append("};")
    lines.append(f"static const uint8_t SPR_{key.upper()}_DUR[] = {{{','.join(str(x) for x in d)}}};")
    meta.append((key, cw, ch, n, x0 - w // 2, y0 - h // 2))
    print(key, cw, ch, n, x0 - w // 2, y0 - h // 2, y1 - h // 2, file=sys.stderr)
lines.append("")
lines.append("struct SprAnim { const uint16_t* px; const uint8_t* dur; uint8_t w, h, n; int8_t ox, oy; };  // ox/oy: esquina del recorte respecto al centro del cuadro original")
lines.append("static const SprAnim SPR[] = {")
for key, cw, ch, n, ox, oy in meta:
    lines.append(f"  {{SPR_{key.upper()}, SPR_{key.upper()}_DUR, {cw}, {ch}, {n}, {ox}, {oy}}},")
lines.append("};")
lines.append("enum { SPR_IDLE_I, SPR_SLEEP_I, SPR_HURT_I, SPR_TWIRL_I, SPR_WALKR_I, SPR_WALKL_I };")
open(out, "w").write("\n".join(lines) + "\n")

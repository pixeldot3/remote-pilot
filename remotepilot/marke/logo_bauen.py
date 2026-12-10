# Baut Logo (dunkel/hell), Mac-Icon, ICO-Dateien und Vorschau für Remote Pilot (Stil wie Discpilot/Campilot).
# Aufruf: ~/Documents/Trendtreiber/diktor/werkzeuge/venv/bin/python logo_bauen.py  (braucht fontTools + rsvg-convert)
import re, subprocess, os, shutil, struct
from wortmarke import pfade

icon = open("icon.svg").read()
inner = re.search(r"<svg[^>]*>(.*)</svg>", icon, re.S).group(1)
os.makedirs("png", exist_ok=True)

def rsvg(src, dst, w=None, h=None):
    a = ["rsvg-convert"] + (["-w", str(w)] if w else []) + (["-h", str(h)] if h else []) + [src, "-o", dst]
    subprocess.run(a, check=True)

def logo(name, text_farbe, sub_farbe):
    d1, w1 = pfade("montserrat.woff2", "REMOTE PILOT", 800, 110, 196, 120)
    d2, w2 = pfade("montserrat.woff2", "VON TRENDTREIBER", 600, 25, 199, 160, track=4.2)
    breite = int(max(w1 + 34, w2) + 10)
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {breite} 200" width="{breite}" height="200">
  <g transform="translate(0 20) scale(0.3125)">{inner.replace('id="bg"', 'id="bg_' + name + '"').replace('url(#bg)', 'url(#bg_' + name + ')')}</g>
  <path d="{d1}" fill="{text_farbe}"/>
  <circle cx="{w1 + 16}" cy="111" r="10" fill="#2fc1ff"/>
  <path d="{d2}" fill="{sub_farbe}"/>
</svg>'''
    open(f"logo-{name}.svg", "w").write(svg)
    rsvg(f"logo-{name}.svg", f"logo-{name}.png", h=400)

logo("dunkel", "#ffffff", "#8a94a3")
logo("hell", "#111418", "#5b6470")

# Mac-Icon im Apple-Raster
open("icon-mac.svg", "w").write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024"><g transform="translate(100 100) scale(1.609375)">{inner}</g></svg>')
rsvg("icon.svg", "icon-1024.png", w=1024)
rsvg("icon-mac.svg", "icon-mac-1024.png", w=1024)
for s in [16, 24, 32, 48, 64, 128, 256]:
    rsvg("icon.svg", f"png/{s}.png", w=s)

# Tray: einfarbige Vorlage (Bildschirm + Zeiger), schwarz bzw. weiß
for n, c in [("light", "#000000"), ("dark", "#ffffff")]:
    open(f"tray-{n}.svg", "w").write(f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512">
<rect x="56" y="88" width="400" height="272" rx="34" fill="none" stroke="{c}" stroke-width="40"/>
<path d="M196 150 L196 300 L232 266 L258 322 L286 310 L260 254 L310 252 Z" fill="{c}"/>
<rect x="150" y="400" width="212" height="36" rx="18" fill="{c}"/></svg>''')
    rsvg(f"tray-{n}.svg", f"png/tray-{n}-60.png", w=60)

def ico(dst, sizes, src="icon.svg"):
    bilder = []
    for s in sizes:
        p = f"png/_ico{s}.png"; rsvg(src, p, w=s); bilder.append((s, open(p, "rb").read()))
    kopf = struct.pack("<HHH", 0, 1, len(bilder)); off = 6 + 16 * len(bilder); eintr = b""; daten = b""
    for s, b in bilder:
        eintr += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32, len(b), off + len(daten)); daten += b
    open(dst, "wb").write(kopf + eintr + daten)

ico("icon.ico", [16, 24, 32, 48, 64, 128, 256])
ico("tray-icon.ico", [16, 24, 32, 48])

sets = "AppIcon.iconset"; shutil.rmtree(sets, ignore_errors=True); os.mkdir(sets)
for s in [16, 32, 128, 256, 512]:
    for f, n in [(1, f"icon_{s}x{s}.png"), (2, f"icon_{s}x{s}@2x.png")]:
        rsvg("icon-mac.svg", f"{sets}/{n}", w=s * f)
subprocess.run(["iconutil", "-c", "icns", sets, "-o", "AppIcon.icns"], check=True)
shutil.rmtree(sets)

w = int(re.search(r'width="(\d+)"', open("logo-dunkel.svg").read()).group(1))
def body(n): return re.search(r"<svg[^>]*>(.*)</svg>", open(f"logo-{n}.svg").read(), re.S).group(1)
W = w + 80
open("logo-vorschau.svg", "w").write(f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} 560" width="{W}" height="560">
<rect width="{W}" height="280" fill="#111418"/><rect y="280" width="{W}" height="280" fill="#ffffff"/>
<g transform="translate(40 40)">{body("dunkel")}</g><g transform="translate(40 320)">{body("hell")}</g></svg>''')
rsvg("logo-vorschau.svg", "logo-vorschau.png", w=1470)
print("fertig")

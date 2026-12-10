# Erzeugt Wortmarke "DIKTOR" als SVG-Pfade aus Montserrat ExtraBold (800)
import sys
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen

def pfade(fontfile, text, wght, size, x0, y0, track=0):
    f = TTFont(fontfile)
    f = instantiateVariableFont(f, {"wght": wght})
    gs = f.getGlyphSet(); cmap = f.getBestCmap(); upm = f['head'].unitsPerEm
    s = size / upm; x = x0; out = []
    for ch in text:
        g = cmap[ord(ch)]
        pen = SVGPathPen(gs)
        gs[g].draw(TransformPen(pen, (s, 0, 0, -s, x, y0)))
        out.append(pen.getCommands())
        x += gs[g].width * s + track
    return " ".join(out), x - track

if __name__ == "__main__":
    d, w = pfade("montserrat.woff2", "DIKTOR", 800, 100, 0, 100)
    print(d[:80], w)

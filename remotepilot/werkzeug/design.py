#!/usr/bin/env python3
"""Remote-Pilot-Design: Farben und Rundungen wie Discpilot/Campilot (Glas/iOS-Anmutung).

Greift nur innerhalb der Klasse MyTheme in flutter/lib/common.dart ein.
Aufruf:  python3 werkzeug/design.py   (idempotent)
"""
import pathlib, re, sys

APP = pathlib.Path(__file__).resolve().parent.parent.parent
p = APP / "flutter/lib/common.dart"
t = p.read_text(encoding="utf-8")
a = t.index("class MyTheme {")
b = t.index("\nclass ", a + 10)
th = t[a:b]

FARBEN = {
    "static const Color grayBg = Color(0xFFEFEFF2);": "static const Color grayBg = Color(0xFFF1F4F8);",
    "static const Color accent = Color(0xFF0071FF);": "static const Color accent = Color(0xFF1A8CF0);",
    "static const Color accent50 = Color(0x770071FF);": "static const Color accent50 = Color(0x771A8CF0);",
    "static const Color accent80 = Color(0xAA0071FF);": "static const Color accent80 = Color(0xAA1A8CF0);",
    "static const Color idColor = Color(0xFF00B6F0);": "static const Color idColor = Color(0xFF2FC1FF);",
    "static const Color button = Color(0xFF2C8CFF);": "static const Color button = Color(0xFF1A8CF0);",
    "static const Color canvasColor = Color(0xFF212121);": "static const Color canvasColor = Color(0xFF111418);",
    # dunkles Theme: Nacht-Töne der Pilot-Apps
    "scaffoldBackgroundColor: Color(0xFF18191E),": "scaffoldBackgroundColor: Color(0xFF111418),",
    "dialogBackgroundColor: Color(0xFF18191E),": "dialogBackgroundColor: Color(0xFF161A20),",
    "primary: Colors.blue, secondary: accent": "primary: accent, secondary: accent",
}
for alt, neu in FARBEN.items():
    th = th.replace(alt, neu)

# Rundungen: Knöpfe als Pillen, Felder/Menüs weicher – exakte Stellen, damit wiederholbar
def stelle(alt, neu):
    global th
    th = th.replace(alt, neu)

th = re.sub(r"(ElevatedButton\.styleFrom\(\n(?:        [^\n]*\n){1,6}?        shape: RoundedRectangleBorder\(\n          borderRadius: BorderRadius\.circular\()8\.0\)", r"\g<1>22.0)", th)
th = re.sub(r"(OutlinedButton\.styleFrom\(\n(?:        [^\n]*\n){1,6}?        shape: RoundedRectangleBorder\(\n          borderRadius: BorderRadius\.circular\()8\.0\)", r"\g<1>22.0)", th)
stelle("            border: OutlineInputBorder(\n              borderRadius: BorderRadius.circular(8),",
       "            border: OutlineInputBorder(\n              borderRadius: BorderRadius.circular(12),")
stelle("borderRadius: BorderRadius.all(Radius.circular(8.0)),", "borderRadius: BorderRadius.all(Radius.circular(14.0)),")
stelle("Radius.circular(5),", "Radius.circular(10),")
stelle("      elevation: 15,\n      shape: RoundedRectangleBorder(\n        borderRadius: BorderRadius.circular(18.0),",
       "      elevation: 15,\n      shape: RoundedRectangleBorder(\n        borderRadius: BorderRadius.circular(22.0),")

t = t[:a] + th + t[b:]
p.write_text(t, encoding="utf-8")

rest = [k for k in FARBEN if k in th]
if rest:
    print("ACHTUNG, nicht ersetzt:", rest); sys.exit(1)
print("Design angewendet.")

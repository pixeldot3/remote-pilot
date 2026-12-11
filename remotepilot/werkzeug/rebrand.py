#!/usr/bin/env python3
"""Macht aus dem RustDesk-Quellcode in der Repo-Wurzel die Ausgabe „Remote Pilot“.

Gezielte Ersetzungen statt Suchen-und-Ersetzen über alles: So lassen sich
spätere RustDesk-Versionen einspielen (git pull) und das Skript erneut laufen.
Jede Ersetzung meldet laut, wenn sich die Stelle upstream geändert hat.

AGPL-3.0: LICENCE-Datei und Copyright-Zeilen im Quellcode bleiben unverändert.
In der App steht der Hinweis auf RustDesk nur noch unter „Über“.

Aufruf:  python3 werkzeug/rebrand.py
"""
import pathlib, shutil, sys

WURZEL = pathlib.Path(__file__).resolve().parent.parent
APP = WURZEL.parent  # Repo-Wurzel = RustDesk-Code, unsere Teile in remotepilot/
MARKE = WURZEL / "marke"

# ---- Einstellungen -------------------------------------------------------
APP_NAME = "RemotePilot"                 # technischer Name (Pfade, Dienst, Fenstertitel)
ANZEIGE = "Remote Pilot"                 # Anzeigename in Systemdialogen
ORG = "de.trendtreiber"
BUNDLE_ID = "de.trendtreiber.remotepilot"
SERVER = "rp.trendtreiber.de"            # eigener ID-/Vermittlungsserver (hbbs) – noch einzurichten
SERVER_KEY = ""                          # öffentlicher Schlüssel von hbbs (id_ed25519.pub), nach Einrichtung eintragen
APP_URL = "https://www.trendtreiber.de/apps/remotepilot/"
HILFE_URL = APP_URL + "hilfe/"
DATENSCHUTZ_URL = "https://www.trendtreiber.de/datenschutz/"
FIRMA = "Trendtreiber"
# --------------------------------------------------------------------------

fehler = []


def ersetze(datei, alt, neu, alle=False, optional=False):
    p = APP / datei
    t = p.read_text(encoding="utf-8")
    if alt in t:
        t = t.replace(alt, neu) if alle else t.replace(alt, neu, 1)
        p.write_text(t, encoding="utf-8")
    elif neu not in t and not optional:
        fehler.append(f"{datei}: Stelle nicht gefunden → {alt[:70]!r}")


def kopiere(quelle, ziel):
    z = APP / ziel
    z.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(MARKE / quelle, z)


# 1) Kern: Name, Organisation, Server
cfg = "libs/hbb_common/src/config.rs"
ersetze(cfg, 'RwLock::new("com.carriez".to_owned())', f'RwLock::new("{ORG}".to_owned())')
ersetze(cfg, 'APP_NAME: RwLock<String> = RwLock::new("RustDesk".to_owned())',
        f'APP_NAME: RwLock<String> = RwLock::new("{APP_NAME}".to_owned())')
ersetze(cfg, 'pub const RENDEZVOUS_SERVERS: &[&str] = &["rs-ny.rustdesk.com"];',
        f'pub const RENDEZVOUS_SERVERS: &[&str] = &["{SERVER}"];')
alt_key = 'pub const RS_PUB_KEY: &str = "OeVuKk5nlHiXp+APNn0Y3pC1Iwpwn44JGqrQCsWqmBw=";'
t = (APP / cfg).read_text()
if alt_key in t or "pub const RS_PUB_KEY" in t:
    import re
    t = re.sub(r'pub const RS_PUB_KEY: &str = "[^"]*";', f'pub const RS_PUB_KEY: &str = "{SERVER_KEY}";', t)
    (APP / cfg).write_text(t)

# 2) Fernbild passt sich standardmäßig ans Fenster an (statt Originalgröße → abgeschnitten)
ersetze(cfg, 'keys::OPTION_VIEW_STYLE => self.get_string(key, "original", vec!["adaptive"]),',
        'keys::OPTION_VIEW_STYLE => self.get_string(key, "adaptive", vec!["original"]),')

# 3) Standard-Verwaltungsserver nicht mehr admin.rustdesk.com
ersetze("src/common.rs", '    "https://admin.rustdesk.com".to_owned()\n}',
        f'    "https://{SERVER}".to_owned()\n}}')

# 4) Links in der Oberfläche
for d in ["flutter/lib/desktop/pages/desktop_setting_page.dart", "flutter/lib/desktop/pages/install_page.dart",
          "flutter/lib/mobile/pages/settings_page.dart"]:
    ersetze(d, "https://rustdesk.com/privacy.html", DATENSCHUTZ_URL, alle=True)
for d in ["flutter/lib/desktop/pages/desktop_home_page.dart", "flutter/lib/mobile/pages/connection_page.dart"]:
    ersetze(d, "https://rustdesk.com/download", APP_URL, alle=True)
ersetze("flutter/lib/desktop/pages/connection_page.dart", "https://rustdesk.com/pricing", APP_URL, alle=True)
ersetze("flutter/lib/desktop/pages/desktop_home_page.dart", "https://rustdesk.com/docs/en/client/linux/", HILFE_URL, alle=True)
ersetze("flutter/lib/common.dart", "https://rustdesk.com/docs/en/self-host/client-configuration/advanced-settings/", HILFE_URL)
ersetze("src/client.rs", "https://rustdesk.com/docs/en/manual/linux/", HILFE_URL, alle=True)
ersetze("src/lang/en.rs", "https://rustdesk.com/docs/en/client/mac/", HILFE_URL)
ersetze("src/lang/en.rs", "https://rustdesk.com/docs/en/client/linux/", HILFE_URL)
for d in ["flutter/lib/desktop/pages/desktop_setting_page.dart", "flutter/lib/mobile/pages/settings_page.dart"]:
    ersetze(d, "'https://rustdesk.com'", f"'{APP_URL}'", alle=True, optional=True)
    ersetze(d, "https://rustdesk.com/'", f"{APP_URL}'", alle=True, optional=True)

ersetze("flutter/lib/mobile/pages/settings_page.dart", "child: Text('rustdesk.com',", "child: Text('trendtreiber.de',", alle=True)

# 5) Kein „Powered by RustDesk“ auf der Startseite
ersetze("flutter/lib/common.dart",
        "Widget loadPowered(BuildContext context) {\n  if (bind.mainGetBuildinOption(key: \"hide-powered-by-me\") == 'Y') {",
        "Widget loadPowered(BuildContext context) {\n  if (true) {  // Remote Pilot: Hinweis nur unter „Über“")

# 6) „Über“: eigene Firma + der eine Lizenzhinweis auf RustDesk
ersetze("flutter/lib/desktop/pages/desktop_setting_page.dart",
        "'Copyright © ${DateTime.now().toString().substring(0, 4)} Purslane Tech Pte. Ltd.\\n$license',",
        f"'Copyright © ${{DateTime.now().toString().substring(0, 4)}} {FIRMA}\\n'\n"
        "                            'Basiert auf RustDesk (© Purslane Tech Pte. Ltd.), lizenziert unter AGPL-3.0.\\n$license',")
ersetze("flutter/lib/desktop/pages/desktop_setting_page.dart",
        "decoration: const BoxDecoration(color: Color(0xFF2c8cff)),",
        "decoration: BoxDecoration(color: const Color(0xFF111418), borderRadius: BorderRadius.circular(16)),")

# 6b) RustDesk-Werbespruch auf der Über-Seite durch eigenen ersetzen
ersetze("src/lang/de.rs", '("Slogan_tip", "Mit Herzblut programmiert - in einer Welt, die im Chaos versinkt!"),',
        '("Slogan_tip", "Fernwartung mit KI-Pilot – Sie behalten die Kontrolle."),')
ersetze("src/lang/en.rs", '("Slogan_tip", "Made with heart in this chaotic world!"),',
        '("Slogan_tip", "Remote support with an AI pilot – you stay in control."),')

# 7) macOS-Bündel
x = "flutter/macos/Runner/Configs/AppInfo.xcconfig"
ersetze(x, "PRODUCT_NAME = RustDesk", f"PRODUCT_NAME = {APP_NAME}")
ersetze(x, "PRODUCT_BUNDLE_IDENTIFIER = com.carriez.flutterHbb", f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID}")
ersetze(x, "PRODUCT_COPYRIGHT = Copyright © 2026 Purslane Tech Pte. Ltd. All rights reserved.",
        f"PRODUCT_COPYRIGHT = Copyright © 2026 {FIRMA}. Basiert auf RustDesk (AGPL-3.0).")

ersetze("flutter/macos/Runner.xcodeproj/project.pbxproj", "PRODUCT_BUNDLE_IDENTIFIER = com.carriez.rustdesk;",
        f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};", alle=True)
ersetze("flutter/macos/Runner/Info.plist", "<string>com.carriez.rustdesk</string>", f"<string>{BUNDLE_ID}</string>")

# 7b) Mac-Bauskript: Bündel heißt jetzt RemotePilot.app
ersetze("build.py", "RustDesk.app", f"{APP_NAME}.app", alle=True)
ersetze("build.py", '--volname \\"RustDesk Installer\\"', f'--volname \\"{ANZEIGE} Installer\\"')
ersetze("build.py", " rustdesk.dmg ", " remotepilot.dmg ")
ersetze("build.py", 'os.rename("rustdesk.dmg", f"../rustdesk-{version}.dmg")', 'os.rename("remotepilot.dmg", f"../remotepilot-{version}.dmg")')

# 8) Windows-Dateiinfos
rc = "flutter/windows/runner/Runner.rc"
ersetze(rc, 'VALUE "FileDescription", "RustDesk Remote Desktop" "\\0"', f'VALUE "FileDescription", "{ANZEIGE} Fernwartung" "\\0"')
ersetze(rc, 'VALUE "ProductName", "RustDesk" "\\0"', f'VALUE "ProductName", "{ANZEIGE}" "\\0"')
t = (APP / rc).read_text()
import re
t = re.sub(r'VALUE "CompanyName", "[^"]*" "\\0"', f'VALUE "CompanyName", "{FIRMA}" "\\\\0"', t)
t = re.sub(r'VALUE "LegalCopyright", "[^"]*" "\\0"', f'VALUE "LegalCopyright", "Copyright (C) 2026 {FIRMA}" "\\\\0"', t)
(APP / rc).write_text(t)

# 8b) Linux: Desktop-Eintrag und Flatpak (Kennung de.trendtreiber.RemotePilot)
ersetze("res/rustdesk.desktop", "Name=RustDesk", f"Name={ANZEIGE}", optional=True)
ersetze("res/rustdesk.desktop", "GenericName=Remote Desktop", "GenericName=Fernwartung", optional=True)
ersetze("res/rustdesk.desktop", "Comment=Remote Desktop", "Comment=Fernwartung mit KI-Pilot", optional=True)
ersetze("res/rustdesk.desktop", "rdp;remote-desktop;vnc;", "remote-desktop;fernwartung;", optional=True)
ersetze("res/rustdesk.desktop", "teamviewer;", "", optional=True)
ersetze("res/rustdesk.desktop", "Name=Open a New Window", "Name=Neues Fenster", optional=True)
import json
fp = APP / "flatpak/rustdesk.json"
man = json.loads(fp.read_text(encoding="utf-8"))
man["id"] = "de.trendtreiber.RemotePilot"
fp.write_text(json.dumps(man, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
(APP / "flatpak/com.rustdesk.RustDesk.metainfo.xml").write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<component type="desktop-application">
  <id>de.trendtreiber.RemotePilot</id>
  <developer id="de.trendtreiber"><name>{FIRMA}</name></developer>
  <launchable type="desktop-id">de.trendtreiber.RemotePilot.desktop</launchable>
  <metadata_license>CC0-1.0</metadata_license>
  <project_license>AGPL-3.0-only</project_license>
  <name>{ANZEIGE}</name>
  <summary>Fernwartung mit KI-Pilot</summary>
  <description>
    <p>{ANZEIGE} ist eine Fernwartung mit eingebautem KI-Piloten: Die KI analysiert, schl\u00e4gt \u00c4nderungen vor, und der Administrator best\u00e4tigt jeden Schritt selbst.</p>
    <p>Basiert auf RustDesk (AGPL-3.0).</p>
  </description>
  <url type="homepage">{APP_URL}</url>
  <url type="help">{HILFE_URL}</url>
  <categories><category>Network</category><category>RemoteAccess</category></categories>
  <content_rating type="oars-1.1"/>
</component>
""", encoding="utf-8")

# 9) Symbole und Logos
kopiere("icon-1024.png", "res/icon.png")
kopiere("icon-mac-1024.png", "res/mac-icon.png")
for s in [32, 64, 128]:
    kopiere(f"png/{s}.png", f"res/{s}x{s}.png")
kopiere("png/256.png", "res/128x128@2x.png")
kopiere("icon.ico", "res/icon.ico")
kopiere("tray-icon.ico", "res/tray-icon.ico")
kopiere("png/tray-light-60.png", "res/mac-tray-light-x2.png")
kopiere("png/tray-dark-60.png", "res/mac-tray-dark-x2.png")
kopiere("icon.svg", "res/icon.svg")
kopiere("icon.svg", "res/scalable.svg")
kopiere("icon.svg", "flutter/assets/icon.svg")
kopiere("AppIcon.icns", "flutter/macos/Runner/AppIcon.icns")
kopiere("icon.ico", "flutter/windows/runner/resources/app_icon.ico")
kopiere("logo-dunkel.png", "flutter/assets/logo_dark.png")
kopiere("logo-hell.png", "flutter/assets/logo_light.png")
kopiere("logo-hell.png", "flutter/assets/logo.png")

if fehler:
    print("ACHTUNG – diese Stellen haben sich geändert und müssen angepasst werden:")
    print("\n".join("  " + f for f in fehler))
    sys.exit(1)
print("Remote Pilot: Umbenennung vollständig angewendet.")

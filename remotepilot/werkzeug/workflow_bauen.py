#!/usr/bin/env python3
"""Erzeugt .github/workflows/remotepilot-build.yml aus RustDesks flutter-build.yml.

Übernommen werden die Jobs für Windows x64, macOS und Linux-Flatpak (+ Bridge, TopMostWindow).
Dateinamen und Bündelnamen werden auf Deskpilot umgestellt, und nach jedem
Checkout laufen unsere Anpassungs-Skripte (wichtig für das Submodul hbb_common).
Aufruf:  python3 remotepilot/werkzeug/workflow_bauen.py   (nach jedem RustDesk-Update)
"""
import pathlib, re

WURZEL = pathlib.Path(__file__).resolve().parent.parent.parent
quelle = (WURZEL / ".github/workflows/flutter-build.yml").read_text(encoding="utf-8")

kopf_ende = quelle.index("\njobs:\n")
kopf = quelle[:kopf_ende]
jobs_text = quelle[kopf_ende + len("\njobs:\n"):]

# Jobs an der Einrückung (zwei Leerzeichen + Name + Doppelpunkt) zerlegen
teile = re.split(r"(?m)^(?=  [A-Za-z0-9_-]+:\s*$)", jobs_text)
jobs = {}
for t in teile:
    m = re.match(r"  ([A-Za-z0-9_-]+):", t)
    if m:
        jobs[m.group(1)] = t

BEHALTEN = ["generate-bridge", "build-RustDeskTempTopMostWindow", "build-for-windows-flutter", "build-for-macOS",
            "build-rustdesk-linux", "build-flatpak"]
fehlend = [j for j in BEHALTEN if j not in jobs]
if fehlend:
    raise SystemExit(f"Jobs fehlen in flutter-build.yml: {fehlend}")

ANWENDEN = """
      - name: Deskpilot-Anpassungen anwenden
        shell: bash
        run: sh remotepilot/werkzeug/anwenden.sh
"""

FLATPAK_ID = "de.trendtreiber.Deskpilot"

def linux_anpassen(name, t):
    """Linux: intern bleibt das deb 'rustdesk-*' (build.py benennt es nach Cargo.toml),
    veröffentlicht wird nur das Flatpak als deskpilot-*.flatpak."""
    t = re.sub(r"(\n      - name: Checkout source code\n(?:        .*\n)+?          submodules: recursive\n)",
               lambda m: m.group(1) + ANWENDEN.lstrip("\n"), t)
    if name == "build-rustdesk-linux":
        # deb/rpm- und Arch-Pakete nicht veröffentlichen, nur als Zwischenstufe fürs Flatpak behalten
        t, n1 = re.subn(r"\n      - name: Publish debian/rpm package\n(?:        .*\n|\n)+?(?=\n      #|\n      - )", "\n", t, count=1)
        t, n2 = re.subn(r"\n      # only x86_64 for arch since(?:.|\n)*?\Z", "\n", t, count=1)
        if not (n1 and n2):
            raise SystemExit("Linux-Job: Paket-Schritte nicht gefunden")
    if name == "build-flatpak":
        t = t.replace("      - build-rustdesk-linux-sciter\n", "")
        t, n = re.subn(r"\n          - \{\n              target: x86_64-unknown-linux-gnu,\n(?:              .*\n)*?              suffix: \"-sciter\",\n            \}", "", t, count=1)
        if not n or "sciter" in t:
            raise SystemExit("Flatpak-Job: Sciter-Eintrag nicht entfernt")
        t = t.replace("com.rustdesk.RustDesk", FLATPAK_ID)
        t = t.replace("flatpak build-bundle ./repo rustdesk-", "flatpak build-bundle ./repo deskpilot-")
        t = t.replace("flatpak/rustdesk-${{ env.VERSION }}", "flatpak/deskpilot-${{ env.VERSION }}")
    return t

def anpassen(name, t):
    if name in ("build-rustdesk-linux", "build-flatpak"):
        return linux_anpassen(name, t)
    # Windows nur x64 (arm64-Eintrag der Matrix entfernen)
    if name == "build-for-windows-flutter":
        # Das Windows-Abbild bringt kein unzip mehr mit; subosito/flutter-action braucht es.
        a = "      - name: Install flutter\n"
        if a not in t:
            raise SystemExit("Windows-Job: Schritt 'Install flutter' nicht gefunden")
        t = t.replace(a, "      # Das Windows-Abbild bringt kein unzip mehr mit; subosito/flutter-action braucht es.\n"
                         "      - name: Ensure unzip\n        shell: pwsh\n        run: |\n"
                         "          if (-not (Get-Command unzip -ErrorAction SilentlyContinue)) { choco install unzip -y --no-progress }\n"
                         "          Get-Command unzip\n\n" + a, 1)
        t = re.sub(r"\n          - \{\n              target: aarch64-pc-windows-msvc,(?:.|\n)*?\n            \}", "", t, count=1)
    # nach jedem Checkout mit Submodulen unsere Skripte laufen lassen
    t = re.sub(r"(\n      - name: Checkout source code\n(?:        .*\n)+?          submodules: recursive\n)",
               lambda m: m.group(1) + ANWENDEN.lstrip("\n"), t)
    t = t.replace("rustdesk-${{ env.VERSION }}", "deskpilot-${{ env.VERSION }}")
    t = t.replace("RustDesk.app", "Deskpilot.app")
    # Dateimuster der Veröffentlichung / Umbenennung (Release-Dateien heißen deskpilot-*)
    for a, n in [("SignOutput/rustdesk-*.msi", "SignOutput/deskpilot-*.msi"),
                 ("SignOutput/rustdesk-*.exe", "SignOutput/deskpilot-*.exe"),
                 ('rustdesk-${VERSION}', 'deskpilot-${VERSION}'),
                 ("rustdesk*-${{ matrix.job.arch }}.dmg", "deskpilot*-${{ matrix.job.arch }}.dmg"),
                 ("Contents/MacOS/RustDesk ", "Contents/MacOS/Deskpilot ")]:
        t = t.replace(a, n)
    if name == "build-for-macOS":
        # Ohne Apple-Zertifikat: App einheitlich ad hoc signieren, sonst lehnt macOS das
        # von Google signierte FlutterMacOS.framework ab (unterschiedliche Team-IDs).
        a = "      - name: create unsigned dmg\n        if: env.UPLOAD_ARTIFACT == 'true'\n        run: |\n"
        if a not in t:
            raise SystemExit("Mac-Job: Schritt 'create unsigned dmg' nicht gefunden")
        t = t.replace(a, a + "          codesign --force --deep -s - ./flutter/build/macos/Build/Products/Release/Deskpilot.app\n")
    return t

aus = ["# AUTOMATISCH ERZEUGT von remotepilot/werkzeug/workflow_bauen.py – nicht von Hand ändern.\n"]
kopf = kopf.replace("name: Build the flutter version of the RustDesk", "name: Deskpilot bauen")
kopf = re.sub(r"(?s)\non:\n.*?\n(?=\S)", """
on:
  workflow_dispatch:
    inputs:
      plattform:
        description: "Welche Plattform bauen?"
        type: choice
        default: alle
        options: [alle, windows, mac, linux]
  push:
    tags:
      - 'rp-*'
""", kopf, count=1)
kopf = kopf.replace('TAG_NAME: "${{ inputs.upload-tag }}"', 'TAG_NAME: "${{ github.ref_type == \'tag\' && github.ref_name || \'deskpilot-nightly\' }}"')
kopf = kopf.replace('UPLOAD_ARTIFACT: "${{ inputs.upload-artifact }}"', 'UPLOAD_ARTIFACT: "true"')
kopf = kopf.replace('PUBLISH_UPDATE_METADATA: "${{ inputs.publish-update-metadata }}"', 'PUBLISH_UPDATE_METADATA: "false"')
aus.append(kopf)
aus.append("\n\npermissions:\n  contents: write\n\njobs:\n")
PLATTFORM = {"build-RustDeskTempTopMostWindow": "windows", "build-for-windows-flutter": "windows",
             "build-for-macOS": "mac", "build-rustdesk-linux": "linux", "build-flatpak": "linux"}
for j in BEHALTEN:
    t = anpassen(j, jobs[j])
    if j in PLATTFORM:
        bed = f"${{{{ github.event.inputs.plattform == '' || github.event.inputs.plattform == 'alle' || github.event.inputs.plattform == '{PLATTFORM[j]}' }}}}"
        t = re.sub(r"(?m)^    if: .*\n", "", t)
        t = re.sub(r"^(  [A-Za-z0-9_-]+:\n)", lambda m: m.group(1) + f"    if: {bed}\n", t, count=1)
    aus.append(t)
text = "".join(aus)
# Eingaben der aufrufbaren Vorlage gibt es hier nicht mehr
text = text.replace("${{ inputs.upload-artifact }}", "true").replace("${{ !inputs.upload-artifact }}", "false")
text = text.replace("inputs.upload-artifact", "true")
text = text.replace("${{ inputs.publish-update-metadata }}", "false")
# Metadaten-Prüfjob ist nicht übernommen
text = text.replace("    needs: [validate-update-metadata-keys]\n", "")
text = re.sub(r"needs: \[validate-update-metadata-keys, ", "needs: [", text)
if "validate-update-metadata-keys" in text:
    raise SystemExit("validate-update-metadata-keys wird noch referenziert")
# Bridge aus unserem angepassten Code erzeugen (eigene FFI-Funktionen, z. B. cm_pilot_sudo_*)
text = text.replace("    uses: ./.github/workflows/bridge.yml\n", "    uses: ./.github/workflows/remotepilot-bridge.yml\n")
bruecke = (WURZEL / ".github/workflows/bridge.yml").read_text(encoding="utf-8")
anker = "          submodules: recursive\n\n      - name: Install prerequisites\n"
if anker not in bruecke:
    raise SystemExit("bridge.yml: Checkout-Schritt nicht gefunden")
bruecke = bruecke.replace(anker, "          submodules: recursive\n" + ANWENDEN + "\n      - name: Install prerequisites\n", 1)
bruecke = "# AUTOMATISCH ERZEUGT von remotepilot/werkzeug/workflow_bauen.py – nicht von Hand ändern.\n" + bruecke
(WURZEL / ".github/workflows/remotepilot-bridge.yml").write_text(bruecke, encoding="utf-8")
(WURZEL / ".github/workflows/remotepilot-build.yml").write_text(text, encoding="utf-8")
print("remotepilot-build.yml erzeugt:", ", ".join(BEHALTEN))

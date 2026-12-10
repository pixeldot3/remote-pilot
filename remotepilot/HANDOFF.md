# Remote Pilot – Übergabe

Fernwartung von Trendtreiber auf Basis von RustDesk (AGPL-3.0), mit KI-Copilot „Pilot“ (Gemini).
Offene Bezahlversion: Code bleibt offen (AGPL), verkauft wird Dienst/Hosting/Support.

## Aufbau
- Repo **github.com/pixeldot3/remote-pilot** (öffentlicher Fork von rustdesk/rustdesk), lokal `~/Documents/Claude/remote-pilot/`.
  Repo-Wurzel = RustDesk-Code mit unseren angewendeten Änderungen; unsere eigenen Teile liegen in `remotepilot/`.
- RustDesk-Update: `git fetch https://github.com/rustdesk/rustdesk master && git merge FETCH_HEAD` (Konflikte in
  gepatchten Dateien: Upstream-Fassung nehmen), `git submodule update`, dann `sh remotepilot/werkzeug/anwenden.sh`
  und `python3 remotepilot/werkzeug/workflow_bauen.py`.
- `remotepilot/werkzeug/anwenden.sh` – wendet alles an (wiederholbar, meldet laut, wenn sich upstream etwas verschoben hat):
  - `rebrand.py` – Name RemotePilot, Bundle de.trendtreiber.remotepilot, Server, Links, Logos, „Über“ mit dem einzigen
    RustDesk-Lizenzhinweis, Mac-Bauskript auf RemotePilot.app. Einstellungen oben im Skript (SERVER, SERVER_KEY, URLs).
    Das Submodul `libs/hbb_common` (config.rs) wird nicht committet, sondern im Build per anwenden.sh gepatcht.
  - `design.py` – Farben/Rundungen wie Discpilot/Campilot (Cyan #2FC1FF, Blau #1A8CF0, Nacht #111418, Pillen-Knöpfe).
  - `pilot_einbauen.py` – kopiert `remotepilot/pilot/*.dart` nach `flutter/lib/pilot/` und hängt sie ins Fern-Terminal.
- `remotepilot/werkzeug/workflow_bauen.py` – erzeugt `.github/workflows/remotepilot-build.yml` aus RustDesks
  flutter-build.yml (nur Windows x64 + macOS). Start: Actions → „Remote Pilot bauen“ oder Tag `rp-*` pushen.
  Ergebnis: Release `remotepilot-nightly` bzw. Tag-Release mit remotepilot-<ver>-x86_64.exe/.msi/.dmg (unsigniert).
- `remotepilot/pilot/pilot_agent.dart` – Gemini-Anbindung (REST, Function Calling), Lese-Prüfung `istNurLesend`.
- `remotepilot/pilot/pilot_panel.dart` – Glas-Seitenleiste mit Chat, Diagnose-Karten, Freigabe-Karten.
- `remotepilot/marke/` – Symbol, Logo hell/dunkel, ICO/ICNS. Neu: `~/Documents/Trendtreiber/diktor/werkzeuge/venv/bin/python logo_bauen.py`.
- `remotepilot/VERGLEICH.md` – AnyDesk/TeamViewer-Vergleich und Ausbau-Vorschläge.
- Alter lokaler Entwurf: `~/Documents/Claude/remote-pilot-entwurf/` (kann weg, sobald der Build läuft).

## Pilot – Sicherheitsprinzip
- Läuft nur auf der Admin-Seite. Schlüssel als lokale Option `rp-gemini-key` (Modell `rp-gemini-model`, Standard `gemini-flash-latest`).
- Lesende Befehle (Allowlist, keine `; & > $(` usw.) führt Pilot selbst aus – sichtbar im Terminal.
- Andere Befehle → Freigabe-Karte „Ausführen“. Änderungen → „Ins Terminal übernehmen“ tippt ohne Enter; der Admin drückt Enter, dann „Erledigt – Ergebnis prüfen“.
- Ausgaben werden vor dem Senden grob geschwärzt (password=, token= …).
- Datenschutz: Gemini Developer API ist nicht EU-gebunden. Für Kunden mit Bedarf später Vertex AI (EU-Region) oder lokales Modell.

## Stand 10.12.2026
- ✅ Branding, Logo, Design, Fenster-Anpassung (Standard „adaptive“), Pilot-Code.
- ❌ **Noch nicht kompiliert** – Flutter/vcpkg/cmake fehlen auf dem Mac (Installation nur mit Fabians Ja).
- ❌ Eigener Server (hbbs/hbbr) fehlt → `SERVER`/`SERVER_KEY` in rebrand.py sind Platzhalter (rp.trendtreiber.de).
- Windows-/Mac-Build über GitHub Actions (öffentlich, kostenlos). Windows-Programmdatei heißt intern noch rustdesk.exe (Dateiinfo „Remote Pilot“); Umbenennen später, betrifft Dienst-Installation.
- Benötigte Versionen laut RustDesk-Workflow: Flutter 3.24.5, flutter_rust_bridge 1.80, vcpkg 9e593bb, LLVM 15, Rust ≥ 1.81 (mac).

## Nächste Schritte
1. Ersten GitHub-Build prüfen und Fehler beheben.
2. Server auf dem Hostinger-VPS einrichten (Docker rustdesk-server, Ports 21115–21119), Schlüssel in rebrand.py.
3. Bauen, Pilot-Lese-Prüfung mit Tests absichern (`istNurLesend`), echte Sitzung Mac→Windows testen.
4. Ausbau nach VERGLEICH.md (Kunden-Modus, KI-Bericht in CRM, Bildschirm-KI).

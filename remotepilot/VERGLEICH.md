# Remote Pilot vs. AnyDesk / TeamViewer – was normale Nutzer einfacher haben sollten

Stand 10.12.2026. ✅ = schon drin (RustDesk-Basis oder von uns), 🔧 = Vorschlag zum Einbauen.

## Für den Kunden (Otto Normalnutzer)

| # | Was | AnyDesk/TeamViewer | Remote Pilot |
|---|-----|--------------------|--------------|
| 1 | **Kunden-Modus „Hilfe holen“**: eine Datei, Doppelklick, ohne Installation. Große ID + Code, ein großer Knopf „Zulassen“ | TeamViewer QuickSupport, AnyDesk ohne Installation | 🔧 vereinfachtes Kundenfenster, nur ID, Code, Zulassen/Beenden |
| 2 | **Vorkonfigurierte Download-Datei** pro Firma (Server, Logo, Sprache schon drin) | Custom QuickSupport (kostenpflichtig) | 🔧 Konfiguration im Dateinamen/eingebaut, Download unter trendtreiber.de/apps/remotepilot |
| 3 | **Sitzungs-Link per SMS/Mail**: Kunde klickt, Verbindung steht | TeamViewer Session-Link | 🔧 kurzer Link mit Einmal-Code |
| 4 | **Deutsche Oberfläche, große Schrift**, klare Sprache | ja | ✅ Deutsch vorhanden, 🔧 Texte für Laien vereinfachen |
| 5 | **Betrugswarnung** vor dem Zulassen | ja | ✅ vorhanden (RustDesk) |
| 6 | **Sichtbar, wenn die KI arbeitet** + was sie getan hat | – | 🔧 Hinweis beim Kunden „Pilot analysiert …“ |

## Für den Admin (uns)

| # | Was | AnyDesk/TeamViewer | Remote Pilot |
|---|-----|--------------------|--------------|
| 7 | Fernbild **passt sich ans Fenster an** | Standard | ✅ jetzt Standard (vorher Originalgröße) |
| 8 | **Strg+Alt+Entf, Neustart + automatisch wieder verbinden** | ja | ✅ vorhanden (RustDesk) |
| 9 | Mehrere Monitore umschalten | ja | ✅ vorhanden |
| 10 | Dateien per Drag & Drop, Zwischenablage, Chat | ja | ✅ vorhanden |
| 11 | **Fern-Terminal** ohne sichtbares Fenster beim Kunden | TeamViewer nur Pro | ✅ vorhanden, **mit KI-Pilot** |
| 12 | **Unbeaufsichtigter Zugriff** per Assistent einrichten | ja | ✅ technisch da, 🔧 einfacher Assistent „Dauerzugang“ |
| 13 | **Adressbuch** mit Firmen, Geräten, Notizen | ja | 🔧 lokal vorhanden; geteilt braucht eigenen API-Server |
| 14 | **Sitzungsbericht** automatisch | kostenpflichtig | 🔧 KI-Zusammenfassung → als Kommentar in die CRM (crm.trendtreiber.de) |
| 15 | **Sitzungsaufzeichnung** | ja | ✅ vorhanden |
| 16 | **Zeigen/Markieren** auf dem Kundenbildschirm | Whiteboard | 🔧 Laserpointer/Markierung |
| 17 | **KI sieht den Bildschirm** (Fehlerdialog lesen, Klickvorschlag) | TeamViewer AI-Ansätze | 🔧 Phase 2: Bildschirmfoto → Gemini, Vorschlag mit Freigabe |

## Verbindung

| Weg | Möglich? |
|-----|----------|
| Über eigenen Server (ID + Vermittlung), Bild direkt PC↔PC | ✅ Standard, Relais nur als Rückfall |
| **Direkt per IP im selben Netz/VPN, ganz ohne Server** | ✅ „Direkter IP-Zugriff“ (Port 21118). Standardmäßig aus – beim Kunden nur bei Bedarf einschalten, sonst ist der Port im Netz offen |
| Übers Internet ganz ohne Server | ❌ nicht zuverlässig: Router lassen fremde Verbindungen nicht herein. Ein kleiner Vermittlungsserver bleibt nötig |

## Empfehlung für die ersten Ausbaustufen
1. Kunden-Modus (1) + vorkonfigurierte Datei (2) – größter Gewinn für Laien.
2. KI-Sitzungsbericht in die CRM (14).
3. KI mit Bildschirmblick (17).

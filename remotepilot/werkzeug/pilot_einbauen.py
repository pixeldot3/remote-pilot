#!/usr/bin/env python3
"""Baut den KI-Copiloten „Pilot“ in das Fern-Terminal von der Repo-Wurzel ein.

Eigener Code liegt in remotepilot/pilot/*.dart und wird nach flutter/lib/pilot/ kopiert.
Ins RustDesk-Original greifen nur wenige, gezielte Einhängepunkte ein.
Aufruf:  python3 werkzeug/pilot_einbauen.py   (nach rebrand.py; idempotent)
"""
import pathlib, shutil, sys

WURZEL = pathlib.Path(__file__).resolve().parent.parent
APP = WURZEL.parent  # Repo-Wurzel = RustDesk-Code, unsere Teile in remotepilot/
fehler = []


def ersetze(datei, alt, neu):
    p = APP / datei
    t = p.read_text(encoding="utf-8")
    if neu in t:
        return
    if alt not in t:
        fehler.append(f"{datei}: Stelle nicht gefunden → {alt[:70]!r}")
        return
    p.write_text(t.replace(alt, neu, 1), encoding="utf-8")


# Eigene Dateien
ziel = APP / "flutter/lib/pilot"
ziel.mkdir(parents=True, exist_ok=True)
for f in (WURZEL / "pilot").glob("*.dart"):
    shutil.copyfile(f, ziel / f.name)

# TerminalModel: Ausgabe mitlesen + Senden für den Agenten
tm = "flutter/lib/models/terminal_model.dart"
ersetze(tm, "  bool _disposed = false;\n",
        "  bool _disposed = false;\n\n"
        "  /// Remote Pilot: Mitleser der Terminal-Ausgabe (KI-Agent).\n"
        "  final List<void Function(String)> outputTaps = [];\n\n"
        "  /// Remote Pilot: Eingabe des Agenten senden (ohne Tastatur-Semantik).\n"
        "  Future<void> agentSend(String data) => _sendInputPayload(data);\n")
ersetze(tm, "        _writeToTerminal(text, suppressTerminalOutput: suppressTerminalOutput);",
        "        _writeToTerminal(text, suppressTerminalOutput: suppressTerminalOutput);\n"
        "        if (!suppressTerminalOutput) {\n"
        "          for (final tap in List.of(outputTaps)) {\n"
        "            tap(text);\n"
        "          }\n"
        "        }")

# TerminalPage: Seitenleiste + Knopf
tp = "flutter/lib/desktop/pages/terminal_page.dart"
ersetze(tp, "import 'terminal_connection_manager.dart';",
        "import 'terminal_connection_manager.dart';\n"
        "import 'package:flutter_hbb/pilot/pilot_agent.dart';\n"
        "import 'package:flutter_hbb/pilot/pilot_panel.dart';")
ersetze(tp, "  late FFI _ffi;\n  late TerminalModel _terminalModel;\n",
        "  late FFI _ffi;\n  late TerminalModel _terminalModel;\n"
        "  late PilotAgent _pilot;\n  bool _pilotOffen = false;\n")
ersetze(tp, "    _terminalModel = TerminalModel(_ffi, widget.terminalId);\n",
        "    _terminalModel = TerminalModel(_ffi, widget.terminalId);\n"
        "    _pilot = PilotAgent(_terminalModel);\n")
ersetze(tp, "    _terminalModel.dispose();\n    _terminalFocusNode.dispose();",
        "    _pilot.dispose();\n    _terminalModel.dispose();\n    _terminalFocusNode.dispose();")
ersetze(tp, """      body: LayoutBuilder(
        builder: (context, constraints) {
          final heightPx = constraints.maxHeight;
          return TerminalMouseInteraction(""",
        """      body: Stack(children: [
        Positioned.fill(
          right: _pilotOffen ? 412 : 0,
          child: LayoutBuilder(
        builder: (context, constraints) {
          final heightPx = constraints.maxHeight;
          return TerminalMouseInteraction(""")
ersetze(tp, """            },
          );
        },
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;""",
        """            },
          );
        },
      ),
        ),
        if (_pilotOffen)
          Positioned(
            top: 10,
            right: 10,
            bottom: 10,
            width: 392,
            child: PilotPanel(agent: _pilot, onClose: () => setState(() => _pilotOffen = false)),
          )
        else
          Positioned(
            top: 12,
            right: 16,
            child: _PilotKnopf(onTap: () => setState(() => _pilotOffen = true)),
          ),
      ]),
    );
  }

  @override
  bool get wantKeepAlive => true;""")

# Knopf-Widget ans Dateiende
p = APP / tp
t = p.read_text(encoding="utf-8")
if "class _PilotKnopf" not in t:
    t += '''

/// Remote Pilot: schwebender Glas-Knopf, öffnet die Pilot-Seitenleiste.
class _PilotKnopf extends StatelessWidget {
  final VoidCallback onTap;
  const _PilotKnopf({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF2FC1FF), Color(0xFF1A8CF0)]),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [BoxShadow(color: const Color(0xFF2FC1FF).withOpacity(0.35), blurRadius: 18, offset: const Offset(0, 6))],
          ),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.auto_awesome, size: 17, color: Colors.white),
            SizedBox(width: 8),
            Text('Pilot', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ]),
        ),
      ),
    );
  }
}
'''
    p.write_text(t, encoding="utf-8")

# ---- Rust: Admin-Freigabe (askpass) + Flatpak-Terminal auf dem Host -------------
RS = WURZEL / "rust"
shutil.copyfile(RS / "pilot_sudo.rs", APP / "src/pilot_sudo.rs")
ersetze("src/lib.rs", "mod ui_cm_interface;\n", "mod ui_cm_interface;\nmod pilot_sudo;\n")

ts = "src/server/terminal_service.rs"
t_ts = (APP / ts).read_text(encoding="utf-8")
if "crate::pilot_sudo::umgebung()" not in t_ts:
    anker = "        let mut cmd = CommandBuilder::new(&shell);\n"
    if anker not in t_ts:
        fehler.append(f"{ts}: Stelle nicht gefunden → {anker.strip()!r}")
    else:
        einschub = (RS / "terminal_einschub.rs").read_text(encoding="utf-8")
        (APP / ts).write_text(t_ts.replace(anker, anker + einschub, 1), encoding="utf-8")

ff = "src/flutter_ffi.rs"
t_ff = (APP / ff).read_text(encoding="utf-8")
if "fn cm_pilot_sudo_set" not in t_ff:
    anker = "pub fn cm_close_voice_call(id: i32) {\n    crate::ui_cm_interface::close_voice_call(id);\n}\n"
    if anker not in t_ff:
        fehler.append(f"{ff}: Stelle nicht gefunden → cm_close_voice_call")
    else:
        einschub = (RS / "ffi_einschub.rs").read_text(encoding="utf-8")
        (APP / ff).write_text(t_ff.replace(anker, anker + einschub, 1), encoding="utf-8")

# ---- Kunden-Fenster: Box „Admin-Rechte freigeben“ (Linux/Mac) ---------------------
sp = "flutter/lib/desktop/pages/server_page.dart"
ersetze(sp, "import '../../common.dart';\n",
        "import '../../common.dart';\nimport '../../pilot/pilot_freigabe.dart';\n")
ersetze(sp,
        "    final showAccept = model.approveMode != 'password';\n    return Column(\n      mainAxisAlignment: MainAxisAlignment.end,\n      children: [\n",
        "    final showAccept = model.approveMode != 'password';\n    return Column(\n      mainAxisAlignment: MainAxisAlignment.end,\n      children: [\n"
        "        if (!isWindows) const PilotAdminFreigabe(),\n")
ersetze(sp,
        "        client.type_() == ClientType.remote;\n    return Column(\n      mainAxisAlignment: MainAxisAlignment.end,\n      children: [\n",
        "        client.type_() == ClientType.remote;\n    return Column(\n      mainAxisAlignment: MainAxisAlignment.end,\n      children: [\n"
        "        if (!isWindows) const PilotAdminFreigabe(),\n")

# Sitzungsende → Freigabe löschen
sm = "flutter/lib/models/server_model.dart"
ersetze(sm, "      if (desktopType == DesktopType.cm && _clients.isEmpty) {\n        hideCmWindow();",
        "      // Remote Pilot: keine aktive Verbindung mehr → Admin-Freigabe löschen\n"
        "      if (_clients.every((c) => c.disconnected)) bind.cmPilotSudoClear();\n"
        "      if (desktopType == DesktopType.cm && _clients.isEmpty) {\n        hideCmWindow();")

# ---- Oberfläche: Fenstergröße beim ersten Start, Fußzeile, Einführung -------------
cm_ = "flutter/lib/common.dart"
ersetze(cm_, "        // Center the main window only if no position is saved (on first run).\n        if (isWindows || isLinux) {\n          await windowManager.center();\n        }\n",
        "        // Center the main window only if no position is saved (on first run).\n        if (isWindows || isLinux) {\n          await windowManager.center();\n        }\n"
        "        // Remote Pilot: erster Start → Größe passend zu Bildschirm und Skalierung\n"
        "        await rpErsteFenstergroesse();\n")
ersetze(cm_, "import 'package:flutter_hbb/utils/multi_window_manager.dart';\n",
        "import 'package:flutter_hbb/utils/multi_window_manager.dart';\nimport 'package:flutter_hbb/pilot/rp_oberflaeche.dart';\n")

hp = "flutter/lib/desktop/pages/desktop_home_page.dart"
ersetze(hp, "import '../widgets/button.dart';\n", "import '../widgets/button.dart';\nimport '../../pilot/rp_oberflaeche.dart';\n")
ersetze(hp, "                Expanded(child: Container())\n              ],\n",
        "                Expanded(child: Container()),\n                if (!isOutgoingOnly) const RpFussleiste(),\n              ],\n")

rp = "flutter/lib/desktop/pages/remote_page.dart"
ersetze(rp, "import '../widgets/remote_toolbar.dart';\n", "import '../widgets/remote_toolbar.dart';\nimport '../../pilot/rp_oberflaeche.dart';\n")
ersetze(rp, "  void initState() {\n    super.initState();\n",
        "  void initState() {\n    super.initState();\n    rpEinfuehrungZeigen(context);\n")

# Pilot-Leiste links in der Fernsitzung (nur beim Techniker)
ersetze(rp, "import '../../pilot/rp_oberflaeche.dart';\n",
        "import '../../pilot/rp_oberflaeche.dart';\nimport '../../pilot/pilot_desktop.dart';\n")
ersetze(rp, "    return Scaffold(\n      backgroundColor: Theme.of(context).colorScheme.background,\n      body: Obx(() {\n",
        "    return Scaffold(\n      backgroundColor: Theme.of(context).colorScheme.background,\n"
        "      body: PilotSitzungsRahmen(ffi: _ffi, child: Obx(() {\n")
ersetze(rp, "          return bodyWidget();\n        }\n      }),\n    );\n  }\n",
        "          return bodyWidget();\n        }\n      })),\n    );\n  }\n")

md = "flutter/lib/models/model.dart"
# Fernansicht rückt um die Leistenbreite nach rechts – Bildgröße und Mausumrechnung nutzen leftToEdge.
ersetze(md, "  static double get leftToEdge =>\n      isDesktop ? windowBorderWidth + kDragToResizeAreaPadding.left : 0;\n",
        "  /// Remote Pilot: Breite der Pilot-Leiste links (0 = geschlossen).\n"
        "  static double pilotBreite = 0;\n"
        "  static double get leftToEdge =>\n"
        "      (isDesktop ? windowBorderWidth + kDragToResizeAreaPadding.left : 0) + pilotBreite;\n")
# Bildschirmfotos, die Pilot angefordert hat, nicht als Speichern-Dialog zeigen
ersetze(md, "import 'package:flutter_hbb/utils/scale.dart';\n",
        "import 'package:flutter_hbb/utils/scale.dart';\nimport 'package:flutter_hbb/pilot/pilot_bildschirm.dart';\n")
ersetze(md, "  _handleScreenshot(\n      Map<String, dynamic> evt, SessionID sessionId, String peerId) {\n",
        "  _handleScreenshot(\n      Map<String, dynamic> evt, SessionID sessionId, String peerId) {\n"
        "    if (PilotBildschirm.uebernehmeScreenshot(sessionId, evt)) return;\n")

# Sitzungsleiste: dunkles Glas, beschriftete Knöpfe, Pilot-Knopf
tb = "flutter/lib/desktop/widgets/remote_toolbar.dart"
ersetze(tb, "import 'package:flutter_hbb/common/widgets/custom_scale_base.dart';\n",
        "import 'package:flutter_hbb/common/widgets/custom_scale_base.dart';\n"
        "import 'package:flutter_hbb/pilot/rp_leiste.dart';\nimport 'package:flutter_hbb/pilot/pilot_desktop.dart';\n")
ersetze(tb, "    toolbarItems.add(_PinMenu(state: widget.state));\n",
        "    toolbarItems.add(_IconMenuButton(\n"
        "        icon: const Icon(Icons.auto_awesome, color: Colors.white),\n"
        "        tooltip: 'Pilot',\n"
        "        color: _ToolbarTheme.blueColor,\n"
        "        hoverColor: _ToolbarTheme.hoverBlueColor,\n"
        "        onPressed: () => PilotSitzungsRahmen.offen.value = !PilotSitzungsRahmen.offen.value));\n"
        "    toolbarItems.add(_PinMenu(state: widget.state));\n")
ersetze(tb, "      width: widget.width ?? _ToolbarTheme.buttonSize,\n      height: _ToolbarTheme.buttonSize,\n",
        "      width: rpKnopfBreite(widget.tooltip, widget.width),\n      height: rpKnopfHoehe(widget.tooltip),\n")
ersetze(tb, "        width: widget.width ?? _ToolbarTheme.buttonSize,\n        height: _ToolbarTheme.buttonSize,\n",
        "        width: rpKnopfBreite(widget.tooltip, widget.width),\n        height: rpKnopfHoehe(widget.tooltip),\n")
ersetze(tb, "                child: Ink(\n                    decoration: BoxDecoration(\n",
        "                child: rpLeistenKachel(tooltip: widget.tooltip, hover: hover, farbe: widget.color, original: Ink(\n"
        "                    decoration: BoxDecoration(\n")
ersetze(tb, "                    child: icon)),\n          )),\n",
        "                    child: icon))),\n          )),\n")
ersetze(tb, "                    child: Ink(\n                        decoration: BoxDecoration(\n",
        "                    child: rpLeistenKachel(tooltip: widget.tooltip, hover: hover, farbe: widget.color, original: Ink(\n"
        "                        decoration: BoxDecoration(\n")
ersetze(tb, "                        child: icon))),\n",
        "                        child: icon)))),\n")
ersetze(tb, "final toolbarBorderRadius = BorderRadius.all(Radius.circular(4.0));",
        "final toolbarBorderRadius = BorderRadius.all(Radius.circular(16.0));")
ersetze(tb, "      color: Theme.of(context)\n          .menuBarTheme\n          .style\n          ?.backgroundColor\n"
        "          ?.resolve(MaterialState.values.toSet()),\n      child: SingleChildScrollView(",
        "      color: kRpLeistenFarbe,\n      child: SingleChildScrollView(")
ersetze(tb, "              backgroundColor:\n                  Theme.of(context).menuBarTheme.style?.backgroundColor)),",
        "              backgroundColor: const MaterialStatePropertyAll(Colors.transparent))),")
ersetze(tb, "        border: Border.all(\n          color: borderColor(context),\n          width: 1,\n        ),\n",
        "        border: Border.all(\n          color: Colors.white.withOpacity(0.08),\n          width: 1,\n        ),\n")

if fehler:
    print("ACHTUNG:\n" + "\n".join("  " + f for f in fehler))
    sys.exit(1)
print("Pilot-Agent eingebaut.")

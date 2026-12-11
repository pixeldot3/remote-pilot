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

# Linux-Flatpak: Fern-Terminal auf dem echten System starten, nicht im Sandkasten.
# flatpak-spawn --host braucht --talk-name=org.freedesktop.Flatpak (steht im Manifest).
ersetze("src/server/terminal_service.rs",
        "        #[allow(unused_mut)]\n        let mut cmd = CommandBuilder::new(&shell);\n",
        "        #[allow(unused_mut)]\n        let mut cmd = CommandBuilder::new(&shell);\n"
        "        // Remote Pilot: im Flatpak die Login-Shell des Nutzers auf dem Host starten.\n"
        "        #[cfg(target_os = \"linux\")]\n"
        "        if std::path::Path::new(\"/.flatpak-info\").exists() {\n"
        "            cmd = CommandBuilder::new(\"flatpak-spawn\");\n"
        "            cmd.args([\n"
        "                \"--host\",\n"
        "                \"--watch-bus\",\n"
        "                \"--env=TERM=xterm-256color\",\n"
        "                \"/bin/sh\",\n"
        "                \"-c\",\n"
        "                \"cd \\\"$HOME\\\"; s=$(getent passwd \\\"$(id -un)\\\" | cut -d: -f7); exec \\\"${s:-/bin/bash}\\\" -l\",\n"
        "            ]);\n"
        "            log::debug!(\"Flatpak: Shell per flatpak-spawn --host\");\n"
        "        }\n")

if fehler:
    print("ACHTUNG:\n" + "\n".join("  " + f for f in fehler))
    sys.exit(1)
print("Pilot-Agent eingebaut.")

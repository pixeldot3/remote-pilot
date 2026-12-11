// Remote Pilot – Pilot-Leiste links im Fernsitzungsfenster (nur beim Techniker sichtbar).
//
// Die Leiste schiebt die Fernansicht nach rechts: CanvasModel.pilotBreite fließt in
// leftToEdge ein, damit Bildgröße und Mausumrechnung zur verkleinerten Fläche passen.
// Pilot arbeitet über den Bildschirm (Bild + Maus/Tastatur) und ein verdecktes Fern-Terminal.

import 'package:flutter/material.dart';

import '../common.dart';
import '../consts.dart';
import '../models/model.dart';
import '../models/platform_model.dart';
import '../models/terminal_model.dart';
import 'pilot_agent.dart';
import 'pilot_panel.dart';

const _cyan = Color(0xFF2FC1FF);
const kPilotLeistenBreite = 380.0;
const _kTerminalId = 90;

class PilotSitzungsRahmen extends StatefulWidget {
  final FFI ffi;
  final Widget child;
  const PilotSitzungsRahmen({Key? key, required this.ffi, required this.child}) : super(key: key);

  /// Fensterweit: alle Tabs eines Fensters teilen die Fläche links.
  static final offen = ValueNotifier<bool>(false);

  @override
  State<PilotSitzungsRahmen> createState() => _PilotSitzungsRahmenState();
}

class _PilotSitzungsRahmenState extends State<PilotSitzungsRahmen> {
  PilotAgent? _agent;
  FFI? _termFfi;
  TerminalModel? _termModel;

  FFI get ffi => widget.ffi;

  @override
  void initState() {
    super.initState();
    PilotSitzungsRahmen.offen.addListener(_umgeschaltet);
    if (PilotSitzungsRahmen.offen.value) _agentBereit();
  }

  @override
  void dispose() {
    PilotSitzungsRahmen.offen.removeListener(_umgeschaltet);
    _agent?.dispose();
    _termModel?.closeTerminal();
    _termModel?.dispose();
    _termFfi?.close();
    super.dispose();
  }

  void _umgeschaltet() {
    if (!mounted) return;
    CanvasModel.pilotBreite = PilotSitzungsRahmen.offen.value ? kPilotLeistenBreite : 0;
    if (PilotSitzungsRahmen.offen.value) _agentBereit();
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ffi.canvasModel.updateViewStyle();
    });
  }

  void _agentBereit() {
    if (_agent != null) return;
    _agent = PilotAgent.desktop(ffi);
    _terminalVerbinden();
  }

  /// Verdecktes Fern-Terminal über das Sitzungs-Token (kein zweites Kennwort nötig).
  void _terminalVerbinden() {
    try {
      final token = bind.sessionGetConnToken(sessionId: ffi.sessionId);
      if (token == null || token.isEmpty) return;
      final login = bind.sessionGetCommonSync(sessionId: ffi.sessionId, key: 'login_method', param: '') ?? '';
      final t = FFI(null);
      t.start(ffi.id, isTerminal: true, connToken: token, loginMethod: login);
      final m = TerminalModel(t, _kTerminalId);
      t.registerTerminalModel(_kTerminalId, m);
      m.terminal.resize(160, 48, 1280, 768);
      _termFfi = t;
      _termModel = m;
      _agent!.verbindeTerminal(m);
    } catch (e) {
      debugPrint('[Pilot] Fern-Terminal nicht verfügbar: $e');
    }
  }

  void _aktion(String was) {
    final login = bind.sessionGetCommonSync(sessionId: ffi.sessionId, key: 'login_method', param: '') ?? '';
    final token = bind.sessionGetConnToken(sessionId: ffi.sessionId);
    switch (was) {
      case 'dateien':
        connect(context, ffi.id, isFileTransfer: true, loginMethod: login, connToken: token);
      case 'terminal':
        connect(context, ffi.id, isTerminal: true, loginMethod: login, connToken: token);
      case 'cad':
        bind.sessionCtrlAltDel(sessionId: ffi.sessionId);
      case 'sperren':
        bind.sessionLockScreen(sessionId: ffi.sessionId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final offen = PilotSitzungsRahmen.offen.value;
    final dunkel = Theme.of(context).brightness == Brightness.dark;
    return Row(children: [
      if (offen && _agent != null)
        Container(
          width: kPilotLeistenBreite,
          color: dunkel ? const Color(0xFF12161C) : const Color(0xFFEFF3F8),
          padding: const EdgeInsets.fromLTRB(8, 8, 6, 8),
          child: PilotPanel(
            agent: _agent!,
            onClose: () => PilotSitzungsRahmen.offen.value = false,
            aktionen: [
              (Icons.upload_file_rounded, 'Dateien übertragen', () => _aktion('dateien')),
              (Icons.terminal_rounded, 'Terminal öffnen', () => _aktion('terminal')),
              if (ffi.ffiModel.pi.platform == kPeerPlatformWindows)
                (Icons.keyboard_command_key, 'Strg+Alt+Entf', () => _aktion('cad')),
              (Icons.lock_outline_rounded, 'Bildschirm sperren', () => _aktion('sperren')),
            ],
          ),
        ),
      Expanded(
        child: Stack(children: [
          Positioned.fill(child: widget.child),
          if (!offen)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Center(child: _Lasche(onTap: () => PilotSitzungsRahmen.offen.value = true)),
            ),
        ]),
      ),
    ]);
  }
}

/// Schmale Lasche am linken Rand: öffnet Pilot.
class _Lasche extends StatelessWidget {
  final VoidCallback onTap;
  const _Lasche({required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Pilot öffnen – nur du siehst ihn',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: const BorderRadius.horizontal(right: Radius.circular(14)),
            child: Ink(
              width: 30,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_cyan, Color(0xFF1A8CF0)]),
                borderRadius: const BorderRadius.horizontal(right: Radius.circular(14)),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.25), blurRadius: 10, offset: const Offset(2, 2))],
              ),
              child: const Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.auto_awesome, size: 16, color: Colors.white),
                SizedBox(height: 8),
                RotatedBox(
                  quarterTurns: 3,
                  child: Text('PILOT',
                      style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 2)),
                ),
              ]),
            ),
          ),
        ),
      );
}

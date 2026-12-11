// Remote Pilot – Seitenleiste „Pilot“ (Glas-Stil) neben dem Fern-Terminal bzw. links in der Fernsitzung.

import 'dart:io';
import 'dart:ui';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../consts.dart';
import 'pilot_agent.dart';

const _cyan = Color(0xFF2FC1FF);
const _nacht = Color(0xFF111418);

class PilotPanel extends StatefulWidget {
  final PilotAgent agent;
  final VoidCallback onClose;
  /// Sitzungsknöpfe unter dem Kopf (Symbol, Hinweis, Aktion).
  final List<(IconData, String, VoidCallback)> aktionen;
  const PilotPanel({Key? key, required this.agent, required this.onClose, this.aktionen = const []})
      : super(key: key);

  @override
  State<PilotPanel> createState() => _PilotPanelState();
}

class _PilotPanelState extends State<PilotPanel> {
  final _eingabe = TextEditingController();
  final _scroll = ScrollController();
  bool _einstellungen = false;
  bool _ziehtDatei = false;
  final List<PilotAnhang> _anhaenge = [];
  static const _maxAnhang = 15 * 1024 * 1024;

  PilotAgent get a => widget.agent;
  bool get _desktop => a.bildschirm != null;

  Future<void> _dateienAnhaengen(List<String> pfade) async {
    var summe = _anhaenge.fold<int>(0, (s, x) => s + x.daten.length);
    for (final pfad in pfade) {
      final f = File(pfad);
      if (!await f.exists()) continue;
      final groesse = await f.length();
      final name = pfad.split(Platform.pathSeparator).last;
      if (summe + groesse > _maxAnhang) {
        _hinweis('„$name“ ist zu groß für den Chat (zusammen höchstens 15 MB). Für den Kunden-PC: „Dateien übertragen“.');
        continue;
      }
      summe += groesse;
      _anhaenge.add(PilotAnhang(name, PilotAnhang.mimeFuer(name), await f.readAsBytes()));
    }
    if (mounted) setState(() {});
  }

  Future<void> _waehlen() async {
    final r = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (r == null) return;
    await _dateienAnhaengen(r.files.map((f) => f.path).whereType<String>().toList());
  }

  void _hinweis(String t) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));
  }

  @override
  void initState() {
    super.initState();
    a.addListener(_neu);
    _einstellungen = a.schluessel.isEmpty;
  }

  @override
  void dispose() {
    a.removeListener(_neu);
    _eingabe.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _neu() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  void _senden() {
    final t = _eingabe.text;
    if (t.trim().isEmpty && _anhaenge.isEmpty) return;
    _eingabe.clear();
    final anh = List.of(_anhaenge);
    setState(() => _anhaenge.clear());
    a.frage(t, anhaenge: anh);
  }

  @override
  Widget build(BuildContext context) {
    final dunkel = Theme.of(context).brightness == Brightness.dark;
    return DropTarget(
      onDragEntered: (_) => setState(() => _ziehtDatei = true),
      onDragExited: (_) => setState(() => _ziehtDatei = false),
      onDragDone: (d) {
        setState(() => _ziehtDatei = false);
        _dateienAnhaengen(d.files.map((f) => f.path).toList());
      },
      child: _rahmen(dunkel),
    );
  }

  Widget _rahmen(bool dunkel) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          decoration: BoxDecoration(
            color: (dunkel ? const Color(0xFF1B2028) : Colors.white).withOpacity(dunkel ? 0.72 : 0.78),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: _ziehtDatei ? _cyan : Colors.white.withOpacity(dunkel ? 0.08 : 0.6), width: _ziehtDatei ? 2 : 1),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.18), blurRadius: 30, offset: const Offset(0, 10))],
          ),
          child: Column(children: [
            _kopf(dunkel),
            if (widget.aktionen.isNotEmpty) _aktionsLeiste(dunkel),
            if (_einstellungen) _einstellungsFeld(dunkel),
            Expanded(
              child: a.nachrichten.isEmpty
                  ? _leer(dunkel)
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                      itemCount: a.nachrichten.length + (a.denkt ? 1 : 0),
                      itemBuilder: (c, i) => i >= a.nachrichten.length ? _denkt(dunkel) : _nachricht(a.nachrichten[i], dunkel),
                    ),
            ),
            _eingabeZeile(dunkel),
          ]),
        ),
      ),
    );
  }

  Widget _kopf(bool dunkel) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Row(children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [_cyan, Color(0xFF1A8CF0)]),
                borderRadius: BorderRadius.circular(9)),
            child: const Icon(Icons.auto_awesome, size: 17, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Pilot', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: dunkel ? Colors.white : _nacht)),
              Text('${_desktop ? 'Sieht und bedient den Bildschirm' : 'KI-Analyse'} · ${a.plattform}', style: TextStyle(fontSize: 11, color: dunkel ? Colors.white54 : Colors.black45)),
            ]),
          ),
          _rundKnopf(Icons.add_comment_outlined, 'Neues Gespräch', a.neu, dunkel),
          _rundKnopf(Icons.tune, 'Einstellungen', () => setState(() => _einstellungen = !_einstellungen), dunkel),
          _rundKnopf(Icons.close, 'Schließen', widget.onClose, dunkel),
        ]),
      );

  Widget _aktionsLeiste(bool dunkel) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: Row(children: [
          for (final (symbol, tip, f) in widget.aktionen)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tooltip(
                message: tip,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: f,
                  child: Ink(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: dunkel ? Colors.white.withOpacity(0.07) : Colors.black.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(symbol, size: 17, color: dunkel ? Colors.white70 : Colors.black54),
                  ),
                ),
              ),
            ),
          const Spacer(),
          if (_desktop)
            Tooltip(
              message: a.hatTerminal ? 'Verdecktes Fern-Terminal verbunden' : 'Kein Fern-Terminal – Pilot arbeitet nur über den Bildschirm',
              child: Icon(Icons.circle, size: 9, color: a.hatTerminal ? const Color(0xFF17C964) : const Color(0xFFF5A524)),
            ),
        ]),
      );

  Widget _rundKnopf(IconData i, String tip, VoidCallback f, bool dunkel) => Tooltip(
        message: tip,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: f,
          child: Padding(
              padding: const EdgeInsets.all(7),
              child: Icon(i, size: 18, color: dunkel ? Colors.white70 : Colors.black54)),
        ),
      );

  Widget _einstellungsFeld(bool dunkel) {
    final k = TextEditingController(text: a.schluessel);
    final m = TextEditingController(text: a.modell);
    return _glasKarte(
      dunkel,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Gemini-Zugang', style: TextStyle(fontWeight: FontWeight.w600, color: dunkel ? Colors.white : _nacht)),
        const SizedBox(height: 8),
        _feld(k, 'API-Schlüssel', dunkel, verdeckt: true),
        const SizedBox(height: 8),
        _feld(m, 'Modell (z. B. $kPilotDefaultModel)', dunkel),
        const SizedBox(height: 6),
        Text('Der Schlüssel bleibt auf diesem Rechner. Beim Kunden wird nichts installiert.',
            style: TextStyle(fontSize: 11, color: dunkel ? Colors.white54 : Colors.black45)),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: _pille('Speichern', Icons.check, () async {
            await a.setzeSchluessel(k.text);
            await a.setzeModell(m.text);
            setState(() => _einstellungen = false);
          }, primaer: true),
        ),
      ]),
    );
  }

  /// Startvorschläge passend zum Betriebssystem der Gegenstelle.
  List<String> _vorschlaege() {
    final p = a.plattform;
    final speziell = p == kPeerPlatformWindows
        ? 'Welche Gruppenrichtlinien greifen?'
        : p == kPeerPlatformMacOS
            ? 'Warum ist der Mac so langsam?'
            : 'Welche Dienste sind fehlgeschlagen?';
    if (_desktop) {
      return [
        'Was ist gerade auf dem Bildschirm offen?',
        'Mach eine Systemanalyse',
        p == kPeerPlatformWindows ? 'Öffne die Druckereinstellungen' : 'Öffne die Systemeinstellungen',
        'Drucker druckt nicht',
      ];
    }
    return ['Mach eine Systemanalyse', 'Sind Updates offen?', speziell, 'Drucker druckt nicht'];
  }

  Widget _leer(bool dunkel) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.auto_awesome, size: 36, color: _cyan.withOpacity(0.9)),
            const SizedBox(height: 12),
            Text('Was ist los auf dem Rechner?',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: dunkel ? Colors.white : _nacht)),
            const SizedBox(height: 6),
            Text(
                _desktop
                    ? 'Sag Pilot, was zu tun ist – er sieht den Bildschirm des Kunden, öffnet Menüs, Einstellungen und Ordner und nutzt nebenbei das Terminal. '
                        'Hinsehen und Lesen geht sofort; bevor er klickt oder tippt, gibst du die Aufgabe einmal frei. Dateien kannst du hier hineinziehen. '
                        'Bildschirmfotos gehen dabei an Google Gemini. Nur du siehst diese Leiste.'
                    : 'Beschreib das Problem – Pilot untersucht den Rechner selbst. Er liest nur; bevor er etwas ändert, fragt er dich, ein Klick gibt frei. '
                        'Dein Gemini-Schlüssel bleibt auf deinem Rechner, das Admin-Kennwort des Kunden auf seinem.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: dunkel ? Colors.white60 : Colors.black54)),
            const SizedBox(height: 14),
            Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
              for (final v in _vorschlaege())
                ActionChip(
                  label: Text(v, style: const TextStyle(fontSize: 12)),
                  shape: const StadiumBorder(),
                  onPressed: () => a.frage(v),
                ),
            ]),
          ]),
        ),
      );

  Widget _denkt(bool dunkel) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: _cyan)),
          const SizedBox(width: 10),
          Text('Pilot arbeitet …', style: TextStyle(fontSize: 12, color: dunkel ? Colors.white60 : Colors.black54)),
          const Spacer(),
          TextButton(onPressed: a.abbrechen, child: const Text('Stopp')),
        ]),
      );

  Widget _nachricht(PilotNachricht n, bool dunkel) {
    switch (n.rolle) {
      case PilotRolle.nutzer:
        return Align(
          alignment: Alignment.centerRight,
          child: Container(
            margin: const EdgeInsets.only(top: 8, bottom: 4, left: 40),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [_cyan, Color(0xFF1A8CF0)]),
                borderRadius: BorderRadius.circular(18)),
            child: SelectableText(n.text, style: const TextStyle(color: Colors.white, fontSize: 13)),
          ),
        );
      case PilotRolle.pilot:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SelectableText(n.text,
              style: TextStyle(fontSize: 13, height: 1.4, color: dunkel ? Colors.white : _nacht)),
        );
      case PilotRolle.hinweis:
        return _glasKarte(dunkel,
            Text(n.text, style: const TextStyle(fontSize: 12, color: Color(0xFFE5484D))));
      case PilotRolle.befehl:
        return _befehlKarte(n, dunkel);
      case PilotRolle.vorschlag:
        return _vorschlagKarte(n, dunkel);
      case PilotRolle.steuerung:
        return _steuerungKarte(n, dunkel);
      case PilotRolle.aktion:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            n.laeuft
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: _cyan))
                : const Icon(Icons.mouse_outlined, size: 15, color: _cyan),
            const SizedBox(width: 8),
            Expanded(
              child: Text(n.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: dunkel ? Colors.white60 : Colors.black54)),
            ),
          ]),
        );
    }
  }

  Widget _befehlKarte(PilotNachricht n, bool dunkel) => _glasKarte(
        dunkel,
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            dense: true,
            leading: n.laeuft
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _cyan))
                : const Icon(Icons.visibility_outlined, size: 18, color: _cyan),
            title: Text(n.text.isEmpty ? 'Diagnose' : n.text,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: dunkel ? Colors.white : _nacht)),
            subtitle: Text(n.befehl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: dunkel ? Colors.white54 : Colors.black45)),
            children: [_code(n.ausgabe.isEmpty ? '…' : n.ausgabe, dunkel, maxH: 220)],
          ),
        ),
      );

  Widget _vorschlagKarte(PilotNachricht n, bool dunkel) {
    final farbe = n.istAenderung ? const Color(0xFFF5A524) : _cyan;
    final titel = n.istAenderung ? 'Änderung vorgeschlagen' : 'Befehl braucht deine Freigabe';
    return _glasKarte(
      dunkel,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(n.istAenderung ? Icons.build_circle_outlined : Icons.help_outline, size: 18, color: farbe),
          const SizedBox(width: 8),
          Expanded(
              child: Text(titel,
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: dunkel ? Colors.white : _nacht))),
          _statusMarke(n),
        ]),
        if (n.text.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(n.text, style: TextStyle(fontSize: 12.5, height: 1.35, color: dunkel ? Colors.white70 : Colors.black87)),
        ],
        const SizedBox(height: 8),
        _code(n.befehl, dunkel, kopierbar: true),
        if (n.risiko.isNotEmpty) _zeile('Risiko', n.risiko, dunkel),
        if (n.rueckweg.isNotEmpty) _zeile('Rückweg', n.rueckweg, dunkel),
        if (n.ausgabe.isNotEmpty) ...[const SizedBox(height: 6), _code(n.ausgabe, dunkel, maxH: 200)],
        const SizedBox(height: 10),
        if (n.status == VorschlagStatus.offen)
          Wrap(spacing: 8, runSpacing: 8, children: [
            _pille('Ausführen', Icons.play_arrow_rounded, () => a.ausfuehrenLassen(n), primaer: true),
            if (n.istAenderung)
              _pille('Nur ins Terminal', Icons.keyboard_return, () => a.uebernehmen(n)),
            _pille('Ablehnen', Icons.close, () => a.ablehnen(n)),
          ]),
        if (n.status == VorschlagStatus.uebernommen) ...[
          Text('Der Befehl steht im Terminal. Prüfe ihn und drücke dort selbst Enter.',
              style: TextStyle(fontSize: 12, color: dunkel ? Colors.white70 : Colors.black54)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            _pille('Erledigt – Ergebnis prüfen', Icons.fact_check_outlined, () => a.erledigt(n), primaer: true),
            _pille('Doch nicht', Icons.undo, () => a.ablehnen(n, 'Admin hat es sich anders überlegt.')),
          ]),
        ],
      ]),
    );
  }

  Widget _steuerungKarte(PilotNachricht n, bool dunkel) => _glasKarte(
        dunkel,
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.touch_app_outlined, size: 18, color: Color(0xFFF5A524)),
            const SizedBox(width: 8),
            Expanded(
                child: Text('Pilot möchte den Bildschirm bedienen',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: dunkel ? Colors.white : _nacht))),
            _statusMarke(n),
          ]),
          if (n.text.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Erster Schritt: ${n.text}',
                style: TextStyle(fontSize: 12.5, height: 1.35, color: dunkel ? Colors.white70 : Colors.black87)),
          ],
          const SizedBox(height: 6),
          Text('Gilt für diese Aufgabe. Jeder Schritt erscheint hier, „Stopp“ hält Pilot sofort an.',
              style: TextStyle(fontSize: 11.5, color: dunkel ? Colors.white54 : Colors.black45)),
          if (n.status == VorschlagStatus.offen) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _pille('Freigeben', Icons.check_rounded, () => a.steuerungFreigeben(n), primaer: true),
              _pille('Ablehnen', Icons.close, () => a.steuerungAblehnen(n)),
            ]),
          ],
        ]),
      );

  Widget _statusMarke(PilotNachricht n) {
    final (String t, Color c) = switch (n.status) {
      VorschlagStatus.offen => ('offen', const Color(0xFFF5A524)),
      VorschlagStatus.uebernommen => ('im Terminal', _cyan),
      VorschlagStatus.erledigt => ('erledigt', const Color(0xFF17C964)),
      VorschlagStatus.ausgefuehrt => ('ausgeführt', const Color(0xFF17C964)),
      VorschlagStatus.abgelehnt => ('abgelehnt', const Color(0xFFE5484D)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withOpacity(0.15), borderRadius: BorderRadius.circular(20)),
      child: Text(t, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: c)),
    );
  }

  Widget _zeile(String k, String v, bool dunkel) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: RichText(
          text: TextSpan(style: TextStyle(fontSize: 12, color: dunkel ? Colors.white70 : Colors.black87), children: [
            TextSpan(text: '$k: ', style: const TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(text: v),
          ]),
        ),
      );

  Widget _code(String t, bool dunkel, {double maxH = 140, bool kopierbar = false}) => Container(
        width: double.infinity,
        constraints: BoxConstraints(maxHeight: maxH),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: dunkel ? Colors.black.withOpacity(0.35) : const Color(0xFFF1F4F8),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Stack(children: [
          SingleChildScrollView(
            child: SelectableText(t,
                style: TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: dunkel ? const Color(0xFFD6E2F0) : _nacht)),
          ),
          if (kopierbar)
            Positioned(
              right: 0,
              top: 0,
              child: InkWell(
                onTap: () => Clipboard.setData(ClipboardData(text: t)),
                child: Icon(Icons.copy_rounded, size: 15, color: dunkel ? Colors.white38 : Colors.black38),
              ),
            ),
        ]),
      );

  Widget _glasKarte(bool dunkel, Widget kind) => Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: dunkel ? Colors.white.withOpacity(0.06) : Colors.white.withOpacity(0.85),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: dunkel ? Colors.white.withOpacity(0.08) : Colors.black.withOpacity(0.06)),
        ),
        child: kind,
      );

  Widget _pille(String t, IconData i, VoidCallback f, {bool primaer = false}) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: f,
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              gradient: primaer ? const LinearGradient(colors: [_cyan, Color(0xFF1A8CF0)]) : null,
              color: primaer ? null : Colors.grey.withOpacity(0.16),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(i, size: 16, color: primaer ? Colors.white : null),
              const SizedBox(width: 6),
              Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: primaer ? Colors.white : null)),
            ]),
          ),
        ),
      );

  Widget _feld(TextEditingController c, String hinweis, bool dunkel, {bool verdeckt = false}) => TextField(
        controller: c,
        obscureText: verdeckt,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          isDense: true,
          hintText: hinweis,
          filled: true,
          fillColor: dunkel ? Colors.black.withOpacity(0.25) : const Color(0xFFF1F4F8),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      );

  Widget _eingabeZeile(bool dunkel) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_anhaenge.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final x in List.of(_anhaenge))
                  InputChip(
                    avatar: Icon(x.mime.startsWith('image/') ? Icons.image_outlined : Icons.insert_drive_file_outlined, size: 16),
                    label: Text(x.name, style: const TextStyle(fontSize: 11.5), overflow: TextOverflow.ellipsis),
                    onDeleted: () => setState(() => _anhaenge.remove(x)),
                  ),
              ]),
            ),
          Row(children: [
          _rundKnopf(Icons.attach_file_rounded, 'Datei anhängen (oder hineinziehen)', _waehlen, dunkel),
          const SizedBox(width: 4),
          Expanded(
            child: CallbackShortcuts(
              bindings: {const SingleActivator(LogicalKeyboardKey.enter): _senden},
              child: TextField(
                controller: _eingabe,
                minLines: 1,
                maxLines: 4,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: _desktop ? 'Sag Pilot, was zu tun ist …' : 'Frag Pilot …',
                  filled: true,
                  fillColor: dunkel ? Colors.black.withOpacity(0.25) : Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: _senden,
            child: Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                  shape: BoxShape.circle, gradient: LinearGradient(colors: [_cyan, Color(0xFF1A8CF0)])),
              child: const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 20),
            ),
          ),
        ]),
        ]),
      );
}

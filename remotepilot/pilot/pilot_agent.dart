// Remote Pilot – KI-Copilot fürs Fern-Terminal (Gemini).
//
// Ablauf:
//  * Lesende Diagnose-Befehle (Allowlist) führt der Agent selbst im Fern-Terminal aus
//    und liest die Ausgabe zwischen zwei Markierungen mit.
//  * Änderungen werden zur Freigabe-Karte. Ein Klick auf „Ausführen“ genügt: Pilot führt
//    den Befehl selbst aus, liest die Ausgabe und prüft das Ergebnis.
//  * Admin-Rechte: Gibt der Kunde bei sich sein Kennwort frei, beantwortet sein Rechner
//    sudo-Abfragen selbst (askpass). Pilot und Admin sehen das Kennwort nie.
//  * Der API-Schlüssel liegt nur auf dem Admin-Rechner (lokale Option), nie beim Kunden.
//  * Desktop-Modus (Seitenleiste in der Fernsitzung): Pilot sieht den Bildschirm und bedient
//    Maus und Tastatur. Hinsehen geht ohne Rückfrage; bevor er das erste Mal klickt oder
//    tippt, gibt der Admin die Aufgabe einmal frei. „Stopp“ bricht jederzeit ab.

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../consts.dart';
import '../models/model.dart';
import '../models/platform_model.dart';
import '../models/terminal_model.dart';
import 'pilot_bildschirm.dart';

const kPilotKeyOption = 'rp-gemini-key';
const kPilotModelOption = 'rp-gemini-model';
const kPilotDefaultModel = 'gemini-flash-latest';

enum PilotRolle { nutzer, pilot, befehl, vorschlag, hinweis, steuerung, aktion }

enum VorschlagStatus { offen, uebernommen, erledigt, abgelehnt, ausgefuehrt }

/// Datei, die der Admin in den Chat gelegt hat.
class PilotAnhang {
  final String name;
  final String mime;
  final Uint8List daten;
  PilotAnhang(this.name, this.mime, this.daten);

  bool get istText =>
      mime.startsWith('text/') || mime == 'application/json' || mime == 'application/xml';

  static String mimeFuer(String name) {
    final e = name.toLowerCase().split('.').last;
    const m = {
      'png': 'image/png', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'webp': 'image/webp', 'gif': 'image/gif',
      'pdf': 'application/pdf', 'txt': 'text/plain', 'log': 'text/plain', 'md': 'text/plain', 'csv': 'text/csv',
      'json': 'application/json', 'xml': 'application/xml', 'ini': 'text/plain', 'conf': 'text/plain',
      'cfg': 'text/plain', 'ps1': 'text/plain', 'sh': 'text/plain', 'bat': 'text/plain', 'reg': 'text/plain',
      'yaml': 'text/plain', 'yml': 'text/plain', 'html': 'text/html',
    };
    return m[e] ?? 'application/octet-stream';
  }
}

class PilotNachricht {
  final PilotRolle rolle;
  String text;
  String befehl;
  String ausgabe;
  String risiko;
  String rueckweg;
  bool laeuft;
  VorschlagStatus status;
  bool istAenderung;
  Completer<Map<String, dynamic>>? _antwort;

  PilotNachricht(this.rolle,
      {this.text = '',
      this.befehl = '',
      this.ausgabe = '',
      this.risiko = '',
      this.rueckweg = '',
      this.laeuft = false,
      this.istAenderung = false,
      this.status = VorschlagStatus.offen});
}

class PilotAgent with ChangeNotifier {
  TerminalModel? _term;
  final FFI sitzung;
  final PilotBildschirm? bildschirm;
  final List<PilotNachricht> nachrichten = [];
  final List<Map<String, dynamic>> _verlauf = []; // Gemini-"contents"
  bool denkt = false;
  bool _abbrechen = false;
  bool _steuerungFrei = false;
  String? _bildFuerGemini;

  final StringBuffer _mitschnitt = StringBuffer();
  late final void Function(String) _tap = (t) {
    _mitschnitt.write(t);
    if (_mitschnitt.length > 400000) {
      final s = _mitschnitt.toString();
      _mitschnitt
        ..clear()
        ..write(s.substring(s.length - 200000));
    }
  };

  /// Pilot im Fern-Terminal-Fenster.
  PilotAgent(TerminalModel term)
      : sitzung = term.parent,
        bildschirm = null {
    verbindeTerminal(term);
  }

  /// Pilot in der Seitenleiste der Fernsitzung: Bildschirm + verdecktes Terminal.
  PilotAgent.desktop(FFI ffi)
      : sitzung = ffi,
        bildschirm = PilotBildschirm(ffi);

  TerminalModel? get term => _term;
  bool get hatTerminal => _term != null;

  void verbindeTerminal(TerminalModel t) {
    _term?.outputTaps.remove(_tap);
    _term = t;
    _sudoBereit = false;
    t.outputTaps.add(_tap);
    notifyListeners();
  }

  @override
  void dispose() {
    abbrechen();
    _term?.outputTaps.remove(_tap);
    super.dispose();
  }

  bool _sudoBereit = false;

  String get plattform => sitzung.ffiModel.pi.platform;
  bool get istWindows => plattform == kPeerPlatformWindows;

  String get schluessel => bind.mainGetLocalOption(key: kPilotKeyOption);
  String get modell {
    final m = bind.mainGetLocalOption(key: kPilotModelOption);
    return m.isEmpty ? kPilotDefaultModel : m;
  }

  Future<void> setzeSchluessel(String k) =>
      bind.mainSetLocalOption(key: kPilotKeyOption, value: k.trim());
  Future<void> setzeModell(String m) =>
      bind.mainSetLocalOption(key: kPilotModelOption, value: m.trim());

  void abbrechen() {
    _abbrechen = true;
    for (final n in nachrichten) {
      if (n._antwort != null && !n._antwort!.isCompleted) {
        n._antwort!.complete({'ergebnis': 'Vom Admin abgebrochen.', 'frei': false});
      }
    }
  }

  void neu() {
    abbrechen();
    nachrichten.clear();
    _verlauf.clear();
    notifyListeners();
  }

  // ---------------------------------------------------------------- Dialog
  Future<void> frage(String text, {List<PilotAnhang> anhaenge = const []}) async {
    if ((text.trim().isEmpty && anhaenge.isEmpty) || denkt) return;
    if (schluessel.isEmpty) {
      nachrichten.add(PilotNachricht(PilotRolle.hinweis,
          text: 'Bitte zuerst den Gemini-API-Schlüssel in den Einstellungen (Zahnrad) eintragen.'));
      notifyListeners();
      return;
    }
    _abbrechen = false;
    _steuerungFrei = false;
    final namen = anhaenge.map((a) => '📎 ${a.name}').join('\n');
    nachrichten.add(PilotNachricht(PilotRolle.nutzer,
        text: [if (text.trim().isNotEmpty) text.trim(), if (namen.isNotEmpty) namen].join('\n')));
    final teile = <Map<String, dynamic>>[
      {'text': text.trim().isEmpty ? 'Sieh dir die angehängten Dateien an.' : text}
    ];
    for (final a in anhaenge) {
      if (a.istText) {
        var inhalt = utf8.decode(a.daten, allowMalformed: true);
        if (inhalt.length > 60000) inhalt = '${inhalt.substring(0, 60000)}\n… (gekürzt)';
        teile.add({'text': 'Angehängte Datei „${a.name}“:\n$inhalt'});
      } else if (a.mime.startsWith('image/') || a.mime == 'application/pdf') {
        teile.add({'text': 'Angehängte Datei „${a.name}“:'});
        teile.add({
          'inlineData': {'mimeType': a.mime, 'data': base64Encode(a.daten)}
        });
      } else {
        teile.add({'text': 'Angehängte Datei „${a.name}“ (${a.daten.length} Bytes, Typ ${a.mime}) – Inhalt nicht lesbar.'});
      }
    }
    _verlauf.add({'role': 'user', 'parts': teile});
    denkt = true;
    notifyListeners();
    try {
      for (var schritt = 0; schritt < (bildschirm != null ? 80 : 25) && !_abbrechen; schritt++) {
        final antwort = await _gemini();
        final parts = (antwort['parts'] as List?) ?? [];
        _verlauf.add({'role': 'model', 'parts': parts});
        final aufrufe = <Map<String, dynamic>>[];
        for (final p in parts) {
          if (p is Map && p['text'] is String && (p['text'] as String).trim().isNotEmpty && p['thought'] != true) {
            nachrichten.add(PilotNachricht(PilotRolle.pilot, text: (p['text'] as String).trim()));
          }
          if (p is Map && p['functionCall'] is Map) {
            aufrufe.add(Map<String, dynamic>.from(p['functionCall']));
          }
        }
        notifyListeners();
        if (aufrufe.isEmpty) break;
        final antworten = <Map<String, dynamic>>[];
        for (final a in aufrufe) {
          final ergebnis = await _werkzeug(a['name'] as String, Map<String, dynamic>.from(a['args'] ?? {}));
          antworten.add({
            'functionResponse': {'name': a['name'], 'response': ergebnis}
          });
        }
        final bild = _bildFuerGemini;
        _bildFuerGemini = null;
        if (bild != null) {
          _alteBilderEntfernen();
          antworten.add({'text': 'Aktueller Bildschirm der Gegenstelle (Koordinaten 0–1000):'});
          antworten.add({
            'inlineData': {'mimeType': 'image/png', 'data': bild}
          });
        }
        _verlauf.add({'role': 'user', 'parts': antworten});
      }
    } catch (e) {
      nachrichten.add(PilotNachricht(PilotRolle.hinweis, text: 'Fehler: $e'));
    } finally {
      denkt = false;
      notifyListeners();
    }
  }

  /// Nur das neueste Bildschirmfoto bleibt im Verlauf, ältere werden durch Text ersetzt.
  void _alteBilderEntfernen() {
    for (final c in _verlauf) {
      final parts = c['parts'];
      if (c['role'] != 'user' || parts is! List) continue;
      for (var i = 0; i + 1 < parts.length; i++) {
        final p = parts[i];
        if (p is Map && '${p['text']}'.startsWith('Aktueller Bildschirm der Gegenstelle') && parts[i + 1] is Map && parts[i + 1]['inlineData'] != null) {
          parts[i + 1] = {'text': '(älteres Bildschirmfoto entfernt)'};
        }
      }
    }
  }

  // -------------------------------------------------------------- Werkzeuge
  Future<Map<String, dynamic>> _werkzeug(String name, Map<String, dynamic> args) async {
    final befehl = (args['command'] ?? '').toString().trim();
    if (bildschirm != null && _desktopNamen.contains(name)) return _desktop(name, args);
    switch (name) {
      case 'run_diagnostic':
        if (befehl.isEmpty) return {'fehler': 'Kein Befehl angegeben.'};
        if (istNurLesend(befehl, istWindows)) {
          final n = PilotNachricht(PilotRolle.befehl,
              befehl: befehl, text: (args['purpose'] ?? '').toString(), laeuft: true);
          nachrichten.add(n);
          notifyListeners();
          final aus = await _ausfuehren(befehl);
          n
            ..ausgabe = aus
            ..laeuft = false;
          notifyListeners();
          return {'ausgabe': _schwaerzen(aus)};
        }
        // Nicht sicher lesend → Admin entscheidet, ob ausgeführt wird
        return _freigabe(befehl, (args['purpose'] ?? '').toString(),
            'Befehl steht nicht auf der Liste der rein lesenden Befehle.', '', false);
      case 'propose_change':
        if (befehl.isEmpty) return {'fehler': 'Kein Befehl angegeben.'};
        return _freigabe(befehl, (args['explanation'] ?? '').toString(),
            (args['risk'] ?? '').toString(), (args['rollback'] ?? '').toString(), true);
      default:
        return {'fehler': 'Unbekanntes Werkzeug $name'};
    }
  }

  // ------------------------------------------------------------- Bildschirm
  static const _desktopNamen = {'look_at_screen', 'click', 'type_text', 'press_keys', 'scroll', 'drag'};

  Future<Map<String, dynamic>> _desktop(String name, Map<String, dynamic> a) async {
    final b = bildschirm!;
    num z(String k) => (a[k] is num) ? a[k] as num : num.tryParse('${a[k]}') ?? -1;
    final zweck = (a['purpose'] ?? '').toString();
    if (name != 'look_at_screen') {
      if (!_steuerungFrei) {
        final ok = await _steuerungAnfragen(zweck);
        if (!ok) return {'ergebnis': 'Der Admin hat die Bedienung des Bildschirms nicht freigegeben. Frage nach oder nutze lesende Befehle.'};
      }
      if (_abbrechen) return {'ergebnis': 'Vom Admin abgebrochen.'};
    }
    var erledigt = true;
    String beschreibung;
    switch (name) {
      case 'look_at_screen':
        beschreibung = 'Sieht sich den Bildschirm an';
      case 'click':
        final taste = {'right': 'right', 'middle': 'wheel'}[a['button']] ?? 'left';
        final doppelt = a['double'] == true;
        erledigt = await b.klicken(z('x'), z('y'), taste: taste, doppelt: doppelt);
        beschreibung = '${doppelt ? 'Doppelklick' : taste == 'right' ? 'Rechtsklick' : 'Klick'}: $zweck';
      case 'type_text':
        final text = (a['text'] ?? '').toString();
        await b.tippen(text);
        beschreibung = 'Tippt „${text.length > 60 ? '${text.substring(0, 60)}…' : text}“';
      case 'press_keys':
        final k = (a['keys'] ?? '').toString();
        erledigt = await b.taste(k);
        if (!erledigt) return {'fehler': 'Unbekannte Taste „$k“. Beispiele: enter, tab, escape, ctrl+c, alt+f4, win+r, cmd+space, f5.'};
        beschreibung = 'Taste $k${zweck.isNotEmpty ? ': $zweck' : ''}';
      case 'scroll':
        final runter = a['direction'] != 'up';
        erledigt = await b.scrollen(z('x'), z('y'), runter: runter, schritte: z('amount') > 0 ? z('amount').toInt() : 3);
        beschreibung = 'Scrollt ${runter ? 'nach unten' : 'nach oben'}';
      case 'drag':
        erledigt = await b.ziehen(z('x1'), z('y1'), z('x2'), z('y2'));
        beschreibung = 'Zieht: $zweck';
      default:
        return {'fehler': 'Unbekanntes Werkzeug $name'};
    }
    if (!erledigt) return {'fehler': 'Koordinaten ungültig oder Bildschirm nicht bereit.'};
    final n = PilotNachricht(PilotRolle.aktion, text: beschreibung, laeuft: true);
    nachrichten.add(n);
    notifyListeners();
    if (name != 'look_at_screen') {
      final w = (a['wait_ms'] is num) ? (a['wait_ms'] as num).toInt().clamp(200, 8000).toInt() : 900;
      await Future.delayed(Duration(milliseconds: w));
    }
    try {
      _bildFuerGemini = await b.bild();
    } catch (e) {
      n.laeuft = false;
      notifyListeners();
      return {'ergebnis': name == 'look_at_screen' ? 'Kein Bild: $e' : 'Ausgeführt, aber kein neues Bild: $e'};
    }
    n.laeuft = false;
    notifyListeners();
    return {'ergebnis': name == 'look_at_screen' ? 'Bild folgt.' : 'Ausgeführt. Neues Bild folgt – prüfe, ob es geklappt hat.'};
  }

  Future<bool> _steuerungAnfragen(String zweck) async {
    final n = PilotNachricht(PilotRolle.steuerung, text: zweck);
    n._antwort = Completer();
    nachrichten.add(n);
    notifyListeners();
    final r = await n._antwort!.future;
    return r['frei'] == true;
  }

  /// Admin gibt die Bedienung für die laufende Aufgabe frei.
  void steuerungFreigeben(PilotNachricht n) {
    if (n._antwort == null || n._antwort!.isCompleted) return;
    _steuerungFrei = true;
    n.status = VorschlagStatus.ausgefuehrt;
    notifyListeners();
    n._antwort!.complete({'frei': true});
  }

  void steuerungAblehnen(PilotNachricht n) {
    if (n._antwort == null || n._antwort!.isCompleted) return;
    n.status = VorschlagStatus.abgelehnt;
    notifyListeners();
    n._antwort!.complete({'frei': false});
  }

  Future<Map<String, dynamic>> _freigabe(
      String befehl, String text, String risiko, String rueckweg, bool aenderung) async {
    final n = PilotNachricht(PilotRolle.vorschlag,
        befehl: befehl, text: text, risiko: risiko, rueckweg: rueckweg, istAenderung: aenderung);
    n._antwort = Completer();
    nachrichten.add(n);
    notifyListeners();
    return n._antwort!.future;
  }

  /// Admin: Lesebefehl außerhalb der Liste trotzdem ausführen lassen.
  Future<void> ausfuehrenLassen(PilotNachricht n) async {
    if (n._antwort == null || n._antwort!.isCompleted) return;
    n
      ..status = VorschlagStatus.ausgefuehrt
      ..laeuft = true;
    notifyListeners();
    final aus = await _ausfuehren(n.befehl,
        frist: n.istAenderung ? const Duration(minutes: 15) : const Duration(seconds: 90));
    n
      ..ausgabe = aus
      ..laeuft = false;
    notifyListeners();
    n._antwort!.complete(n.istAenderung
        ? {
            'ergebnis': 'Der Admin hat die Änderung freigegeben, sie wurde ausgeführt. Ausgabe:\n${_schwaerzen(aus)}\n'
                'Prüfe das Ergebnis mit einem lesenden Befehl.'
          }
        : {'ausgabe': _schwaerzen(aus)});
  }

  /// Admin: Änderung ins Terminal tippen (ohne Enter).
  Future<void> uebernehmen(PilotNachricht n) async {
    final term = _term;
    if (n.status != VorschlagStatus.offen || term == null) return;
    n.status = VorschlagStatus.uebernommen;
    notifyListeners();
    await term.agentSend(n.befehl.replaceAll('\r', '').replaceAll('\n', istWindows ? '; ' : ' && '));
  }

  /// Admin hat Enter gedrückt → Agent soll Ergebnis prüfen.
  void erledigt(PilotNachricht n) {
    if (n._antwort == null || n._antwort!.isCompleted) return;
    n.status = VorschlagStatus.erledigt;
    notifyListeners();
    final s = _mitschnitt.toString();
    final letzte = _schwaerzen(_ohneAnsi(s.substring(max(0, s.length - 4000))));
    n._antwort!.complete({
      'ergebnis': 'Der Admin hat den Befehl ins Terminal übernommen und selbst mit Enter ausgeführt. '
          'Letzte Terminal-Ausgabe (gekürzt):\n$letzte\nPrüfe das Ergebnis mit einem lesenden Befehl.'
    });
  }

  void ablehnen(PilotNachricht n, [String grund = '']) {
    if (n._antwort == null || n._antwort!.isCompleted) return;
    n.status = VorschlagStatus.abgelehnt;
    notifyListeners();
    n._antwort!.complete({
      'ergebnis': 'Vom Admin abgelehnt.${grund.isNotEmpty ? ' Begründung: $grund' : ''} Schlage einen anderen Weg vor oder frage nach.'
    });
  }

  // ------------------------------------------------- Ausführen + Mitlesen
  Future<String> _ausfuehren(String befehl, {Duration frist = const Duration(seconds: 90)}) async {
    final term = _term;
    if (term == null) {
      return '(Kein Fern-Terminal verfügbar. Nutze den Bildschirm: look_at_screen, click, type_text, press_keys.)';
    }
    final id = Random().nextInt(1 << 30).toRadixString(36);
    final start = 'RPS_$id', ende = 'RPE_$id';
    final String zeile;
    if (istWindows) {
      // Markierung wird zusammengesetzt, damit das Echo der Eingabezeile sie nicht enthält.
      zeile = "& { Write-Output ('RP'+'S_$id'); try { $befehl 2>&1 | Out-String -Width 220 } catch { \$_ | Out-String }; Write-Output ('RP'+'E_$id') }\r";
    } else {
      zeile = "printf 'RP%s\\n' 'S_$id'; { $befehl ; } 2>&1 | head -c 60000; printf 'RP%s\\n' 'E_$id'\r";
    }
    if (!istWindows && !_sudoBereit) {
      // sudo nutzt die Admin-Freigabe des Kunden (askpass), falls vorhanden – sonst wie gewohnt.
      // Das Kennwort selbst sieht hier niemand.
      _sudoBereit = true;
      await term.agentSend(
          ' sudo() { if [ -p "\${RP_KENNWORT:-/nonexistent}" ]; then SUDO_ASKPASS="\$RP_ASKPASS" command sudo -A "\$@"; else command sudo "\$@"; fi; }\r');
      await Future.delayed(const Duration(milliseconds: 300));
    }
    final beginn = _mitschnitt.length;
    await term.agentSend(zeile);
    final bis = DateTime.now().add(frist);
    while (DateTime.now().isBefore(bis) && !_abbrechen) {
      await Future.delayed(const Duration(milliseconds: 250));
      final s = _mitschnitt.length >= beginn ? _mitschnitt.toString().substring(beginn) : _mitschnitt.toString();
      final t = _ohneAnsi(s);
      final a = t.indexOf(start);
      if (a >= 0) {
        final b = t.indexOf(ende, a);
        if (b > a) {
          var aus = t.substring(a + start.length, b).trim();
          if (aus.length > 12000) aus = '${aus.substring(0, 12000)}\n… (gekürzt)';
          return aus.isEmpty ? '(keine Ausgabe)' : aus;
        }
        // sudo fragt im Terminal nach dem Kennwort → Kunde hat keine Admin-Rechte freigegeben
        if (!istWindows && RegExp(r'\[sudo\][^\n]*(:|：)\s*$|^Password:\s*$', multiLine: true).hasMatch(t.substring(a))) {
          return '(sudo wartet auf ein Kennwort. Der Kunde hat keine Admin-Rechte freigegeben. '
              'Der Admin kann das Kennwort im Terminal eingeben oder den Kunden bitten, es in Remote Pilot freizugeben.)';
        }
      }
    }
    return _abbrechen ? '(abgebrochen)' : '(Zeitüberschreitung nach ${frist.inSeconds} s – Befehl läuft evtl. noch)';
  }

  static String _ohneAnsi(String s) => s
      .replaceAll(RegExp(r'\x1B\[[0-?]*[ -/]*[@-~]'), '')
      .replaceAll(RegExp(r'\x1B\][^\x07]*(\x07|\x1B\\)'), '')
      .replaceAll('\r', '');

  static String _schwaerzen(String s) => s.replaceAllMapped(
      RegExp(r'(?i)(password|passwort|kennwort|pwd|secret|token|apikey|api_key|key)(\s*[:=]\s*)(\S+)'),
      (m) => '${m[1]}${m[2]}***');

  // ------------------------------------------------------------- Gemini
  Future<Map<String, dynamic>> _gemini() async {
    final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/${Uri.encodeComponent(modell)}:generateContent');
    final body = {
      'systemInstruction': {
        'parts': [
          {'text': _systemText()}
        ]
      },
      'contents': _verlauf,
      'tools': [
        {'functionDeclarations': [..._werkzeuge, if (bildschirm != null) ..._desktopWerkzeuge]}
      ],
      'generationConfig': {'temperature': 0.2},
    };
    final r = await http
        .post(uri,
            headers: {'Content-Type': 'application/json', 'x-goog-api-key': schluessel},
            body: jsonEncode(body))
        .timeout(const Duration(seconds: 120));
    if (r.statusCode != 200) {
      throw 'Gemini antwortet ${r.statusCode}: ${r.body.length > 400 ? r.body.substring(0, 400) : r.body}';
    }
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final kandidaten = j['candidates'] as List?;
    if (kandidaten == null || kandidaten.isEmpty) throw 'Gemini hat keine Antwort geliefert.';
    return Map<String, dynamic>.from(kandidaten.first['content'] ?? {'parts': []});
  }

  String _systemText() => '''
Du bist „Pilot“, der KI-Assistent in Remote Pilot, einer Fernwartungs-Software von Trendtreiber.
Ein IT-Admin ist ${bildschirm != null ? 'per Fernsitzung (Bildschirm + verdecktes Terminal)' : 'per Fern-Terminal'} mit dem Rechner eines Kunden verbunden. Betriebssystem des Kunden: $plattform.
Shell: ${istWindows ? 'PowerShell' : 'bash/zsh'}.${hatTerminal ? '' : ' Das Terminal ist (noch) nicht verbunden – arbeite über den Bildschirm.'}
${bildschirm != null ? _desktopText() : ''}
Arbeitsweise:
1. Analysiere zuerst gründlich mit run_diagnostic. Nutze nur LESENDE Befehle (z. B. ${istWindows ? 'Get-NetIPConfiguration, ipconfig /all, gpresult /r, Get-WinEvent, Get-Service, Get-ItemProperty auf Registry-Pfade, dsregcmd /status, Test-NetConnection, Resolve-DnsName' : 'ifconfig, networksetup -getinfo, scutil --dns, system_profiler, log show --last 10m, ps, df -h, defaults read'}).
   Ein Befehl pro Aufruf, ohne Umleitungen in Dateien, ohne interaktive Programme, mit begrenzter Ausgabe (z. B. -MaxEvents 30, Select-Object -First 30).
2. Erkläre dem Admin knapp auf Deutsch, was du gefunden hast und was die Ursache ist.
3. Änderungen (Richtlinien, Registry, Dienste, Netzwerk, Installationen, Löschen) NIE über run_diagnostic, sondern nur mit propose_change:
   genau ein Befehl, verständliche Erklärung, Risiko und wie man es rückgängig macht. Der Admin gibt mit einem Klick frei, dann wird der Befehl ausgeführt und du bekommst die Ausgabe.
   Befehle müssen ohne Rückfragen durchlaufen (z. B. dnf -y, apt-get -y, Confirm:\$false). ${istWindows ? 'Admin-Rechte hat das Terminal nur, wenn es als Administrator läuft.' : 'Für Admin-Rechte nutze sudo. Hat der Kunde sein Kennwort freigegeben, läuft sudo ohne Abfrage durch.'}
4. Frage nie nach Passwörtern und gib keine aus. Bleib beim Problem des Admins.
Antworte kurz, sachlich, in ganzen Sätzen.''';

  String _desktopText() => '''
Bildschirm: Du siehst den Bildschirm des Kunden und kannst ihn wie ein Mensch bedienen – Menüs, Startmenü, Datei-Explorer/Finder,
Einstellungen, Systemsteuerung, Programme. Koordinaten sind immer auf 0–1000 normiert (x von links, y von oben), bezogen auf das zuletzt gesehene Bild.
- Sieh dir zuerst mit look_at_screen den Bildschirm an. Nach jeder Aktion bekommst du automatisch ein neues Bild – prüfe es, bevor du weitermachst.
- Bevorzuge Tastenkürzel, wo sie sicher sind (${istWindows ? 'win (Startmenü), win+r (Ausführen), win+i (Einstellungen), win+e (Explorer)' : plattform == kPeerPlatformMacOS ? 'cmd+space (Spotlight), cmd+, (Einstellungen der App), cmd+q' : 'super (Aktivitäten/Starter), ctrl+alt+t (Terminal), alt+f2'}).
- Für reine Informationen ist das Terminal schneller; den Bildschirm nimmst du für Einstellungen, Programme und alles Sichtbare.
- Gib bei jeder Aktion in purpose kurz an, was du tust. Der Admin gibt die Bedienung pro Aufgabe einmal frei.
- Klicke nie auf „Löschen“, „Zurücksetzen“, „Formatieren“, Kauf- oder Zahlungsknöpfe und gib keine Kennwörter ein. Solche Schritte schlägst du dem Admin vor.
- Fenster des Kunden, die nichts mit der Aufgabe zu tun haben (Mails, Chats, private Dateien), öffnest du nicht.
''';

  static final List<Map<String, dynamic>> _desktopWerkzeuge = [
    {
      'name': 'look_at_screen',
      'description': 'Holt ein aktuelles Bild des Kundenbildschirms. Ohne Änderung.',
      'parameters': {'type': 'object', 'properties': {}}
    },
    {
      'name': 'click',
      'description': 'Klickt an eine Stelle des Bildschirms (Koordinaten 0–1000).',
      'parameters': {
        'type': 'object',
        'properties': {
          'x': {'type': 'number'},
          'y': {'type': 'number'},
          'button': {'type': 'string', 'enum': ['left', 'right', 'middle']},
          'double': {'type': 'boolean'},
          'purpose': {'type': 'string', 'description': 'Worauf geklickt wird, kurz auf Deutsch.'},
          'wait_ms': {'type': 'number', 'description': 'Wartezeit vor dem neuen Bild (Standard 900).'}
        },
        'required': ['x', 'y', 'purpose']
      }
    },
    {
      'name': 'type_text',
      'description': 'Tippt Text in das Feld, das gerade den Fokus hat.',
      'parameters': {
        'type': 'object',
        'properties': {
          'text': {'type': 'string'},
          'purpose': {'type': 'string'}
        },
        'required': ['text', 'purpose']
      }
    },
    {
      'name': 'press_keys',
      'description': 'Drückt eine Taste oder Kombination, z. B. enter, tab, escape, ctrl+c, alt+f4, win+r, cmd+space.',
      'parameters': {
        'type': 'object',
        'properties': {
          'keys': {'type': 'string'},
          'purpose': {'type': 'string'},
          'wait_ms': {'type': 'number'}
        },
        'required': ['keys', 'purpose']
      }
    },
    {
      'name': 'scroll',
      'description': 'Scrollt an einer Stelle des Bildschirms.',
      'parameters': {
        'type': 'object',
        'properties': {
          'x': {'type': 'number'},
          'y': {'type': 'number'},
          'direction': {'type': 'string', 'enum': ['up', 'down']},
          'amount': {'type': 'number', 'description': 'Schritte, Standard 3.'},
          'purpose': {'type': 'string'}
        },
        'required': ['x', 'y', 'direction', 'purpose']
      }
    },
    {
      'name': 'drag',
      'description': 'Zieht mit gedrückter linker Maustaste von (x1,y1) nach (x2,y2).',
      'parameters': {
        'type': 'object',
        'properties': {
          'x1': {'type': 'number'},
          'y1': {'type': 'number'},
          'x2': {'type': 'number'},
          'y2': {'type': 'number'},
          'purpose': {'type': 'string'}
        },
        'required': ['x1', 'y1', 'x2', 'y2', 'purpose']
      }
    },
  ];

  static final List<Map<String, dynamic>> _werkzeuge = [
    {
      'name': 'run_diagnostic',
      'description':
          'Führt einen rein lesenden Diagnose-Befehl im Fern-Terminal des Kunden aus und liefert die Ausgabe. Keine Änderungen.',
      'parameters': {
        'type': 'object',
        'properties': {
          'command': {'type': 'string', 'description': 'Genau ein lesender Shell-Befehl.'},
          'purpose': {'type': 'string', 'description': 'Wozu der Befehl dient, ein kurzer Satz auf Deutsch.'}
        },
        'required': ['command', 'purpose']
      }
    },
    {
      'name': 'propose_change',
      'description':
          'Führt eine Änderung aus, nachdem der Admin sie mit einem Klick freigegeben hat, und liefert die Ausgabe.',
      'parameters': {
        'type': 'object',
        'properties': {
          'command': {'type': 'string', 'description': 'Genau ein Befehl, der die Änderung umsetzt.'},
          'explanation': {'type': 'string', 'description': 'Was der Befehl tut und warum, auf Deutsch.'},
          'risk': {'type': 'string', 'description': 'Risiko in einem Satz (niedrig/mittel/hoch + Grund).'},
          'rollback': {'type': 'string', 'description': 'Wie man die Änderung rückgängig macht.'}
        },
        'required': ['command', 'explanation', 'risk', 'rollback']
      }
    }
  ];
}

// ------------------------------------------------------- Lese-Prüfung
/// Konservativ: nur bekannte lesende Befehle, keine Umleitungen, keine Verkettung
/// mit schreibenden Befehlen. Im Zweifel → Freigabe durch den Admin.
bool istNurLesend(String befehl, bool windows) {
  final b = befehl.trim();
  if (b.isEmpty || b.length > 600) return false;
  // Keine Umleitungen, Unterbefehle, Verkettungen oder Zeilenumbrüche.
  if (RegExp(r'[>`;&\n\r]|\$\(').hasMatch(b)) return false;
  final verboten = RegExp(
      r'(?i)\b(set|remove|new|stop|start|restart|clear|disable|enable|install|uninstall|update|add|rename|move|copy|invoke|register|unregister|reset|suspend|resume|mount|dismount|import|export|grant|revoke|lock|unlock|format-volume|repair)-|'
      r'\b(iex|del|erase|rd|rmdir|rm|mv|cp|kill|taskkill|shutdown|reboot|format(?!-)|diskpart|bcdedit|cipher|takeown|icacls|sudo|chmod|chown|launchctl|killall|dd|mkfs|curl|wget|reg\s+(add|delete|import)|netsh\s+\S+\s+(set|add|delete)|sc\s+(config|delete|stop|start)|gpupdate|defaults\s+(write|delete)|networksetup\s+-set|pmset|scutil\s+--set)\b|(^|\s)-(force|repair|w)\b');
  if (verboten.hasMatch(b)) return false;

  final teile = b.split('|').map((s) => s.trim()).toList();
  final erster = teile.first.split(RegExp(r'\s+')).first.toLowerCase();
  final formatierer = RegExp(
      r'^(?i)(select-object|select|where-object|where|\?|sort-object|sort|format-table|ft|format-list|fl|measure-object|out-string|convertto-json|convertto-csv|group-object|findstr|select-string|grep|head|tail|wc|sort|uniq|awk|cut)\b');
  for (final t in teile.skip(1)) {
    if (!formatierer.hasMatch(t)) return false;
  }
  if (windows) {
    if (RegExp(r'^(get|test|resolve|measure|select|find|compare|search)-[a-z]+$').hasMatch(erster)) return true;
    const ok = {
      'ipconfig', 'whoami', 'hostname', 'systeminfo', 'gpresult', 'netstat', 'nslookup', 'ping', 'tracert', 'pathping',
      'route', 'arp', 'getmac', 'dsregcmd', 'tasklist', 'driverquery', 'ver', 'echo', 'type', 'dir', 'tree',
      'wmic', 'query', 'quser', 'qwinsta', 'w32tm', 'klist', 'nltest', 'net', 'sc', 'reg', 'netsh', 'powercfg', 'cmdkey',
      'manage-bde', 'fsutil', 'winver', 'chkdsk', 'sfc', 'dism', 'gci', 'gp', 'gpv', 'gwmi', 'gcim', 'ls', 'cat', 'pwd'
    };
    if (!ok.contains(erster)) return false;
    final rest = b.toLowerCase();
    // Nur die lesenden Unterbefehle dieser Werkzeuge
    if (erster == 'reg' && !RegExp(r'^reg\s+query\b').hasMatch(rest)) return false;
    if (erster == 'ipconfig' && !RegExp(r'^ipconfig(\s+/(all|displaydns))?\s*$').hasMatch(rest)) return false;
    if (erster == 'ping' && RegExp(r'\s[-/]t\b').hasMatch(rest)) return false;
    if (erster == 'route' && !RegExp(r'^route\s+print\b').hasMatch(rest)) return false;
    if (erster == 'arp' && !RegExp(r'^arp\s+-a\b').hasMatch(rest)) return false;
    if (erster == 'klist' && !RegExp(r'^klist(\s+(tickets|tgt|sessions))?\s*$').hasMatch(rest)) return false;
    if (erster == 'nltest' && !RegExp(r'^nltest\s+/(dsgetdc|domain_trusts|sc_query|dclist|dsgetsite)').hasMatch(rest)) return false;
    if (erster == 'sc' && !RegExp(r'^sc\s+(query|qc|queryex|qdescription)\b').hasMatch(rest)) return false;
    if (erster == 'netsh' && !RegExp(r'\b(show|dump)\b').hasMatch(rest)) return false;
    if (erster == 'net' && !RegExp(r'^net\s+(user|localgroup|group|share|use|view|accounts|config|session|statistics)\s*(\S+)?\s*$').hasMatch(rest)) return false;
    if (erster == 'powercfg' && !RegExp(r'^powercfg\s+/(l|list|q|query|a|availablesleepstates|requests|lastwake)\b').hasMatch(rest)) return false;
    if (erster == 'chkdsk' && rest.trim() != 'chkdsk') return false; // ohne /f
    if (erster == 'sfc' && !rest.contains('/verifyonly')) return false;
    if (erster == 'dism' && !RegExp(r'/(checkhealth|scanhealth|get-)').hasMatch(rest)) return false;
    if (erster == 'fsutil' && !RegExp(r'\bquery').hasMatch(rest)) return false;
    if (erster == 'manage-bde' && !rest.contains('-status')) return false;
    if (erster == 'w32tm' && !RegExp(r'/(query|stripchart|tz)').hasMatch(rest)) return false;
    if (erster == 'cmdkey' && !rest.contains('/list')) return false;
    if (erster == 'wmic' && RegExp(r'\b(call|delete|set|create)\b').hasMatch(rest)) return false;
    return true;
  } else {
    const ok = {
      'ls', 'cat', 'head', 'tail', 'ps', 'df', 'du', 'uptime', 'whoami', 'id', 'hostname', 'uname', 'sw_vers',
      'ifconfig', 'ip', 'netstat', 'lsof', 'ping', 'traceroute', 'nslookup', 'dig', 'host', 'route', 'arp', 'scutil',
      'networksetup', 'system_profiler', 'log', 'defaults', 'diskutil', 'mount', 'pmset', 'csrutil', 'spctl', 'profiles',
      'launchctl', 'systemctl', 'journalctl', 'free', 'lsblk', 'env', 'printenv', 'which', 'date', 'grep', 'find', 'stat',
      'file', 'vm_stat', 'sysctl', 'ioreg', 'kextstat', 'pkgutil', 'softwareupdate', 'fdesetup', 'tmutil', 'echo', 'pwd'
    };
    if (!ok.contains(erster)) return false;
    final rest = b.toLowerCase();
    if (erster == 'route' && !RegExp(r'^route\s+(-n\s+)?get\b').hasMatch(rest)) return false;
    if (erster == 'arp' && !RegExp(r'^arp\s+-a').hasMatch(rest)) return false;
    if (erster == 'ip' && RegExp(r'\b(set|add|del|delete|flush|change|replace)\b').hasMatch(rest)) return false;
    if (['mount', 'date', 'env', 'printenv', 'hostname'].contains(erster) && rest.trim() != erster && erster != 'printenv') return false;
    if (erster == 'pkgutil' && !RegExp(r'^pkgutil\s+--(pkgs|pkg-info|files|lsbom)').hasMatch(rest)) return false;
    if (erster == 'csrutil' && !RegExp(r'^csrutil\s+status').hasMatch(rest)) return false;
    if (erster == 'spctl' && !RegExp(r'^spctl\s+(--status|-a\b|--assess)').hasMatch(rest)) return false;
    if (erster == 'journalctl' && RegExp(r'--(vacuum|rotate|flush|sync|relinquish)').hasMatch(rest)) return false;
    if (erster == 'defaults' && !RegExp(r'^defaults\s+(read|domains|find)\b').hasMatch(rest)) return false;
    if (erster == 'networksetup' && !RegExp(r'^networksetup\s+-(get|list)').hasMatch(rest)) return false;
    if (erster == 'scutil' && !RegExp(r'^scutil\s+(--dns|--proxy|--nwi|--get)').hasMatch(rest)) return false;
    if (erster == 'diskutil' && !RegExp(r'^diskutil\s+(list|info|apfs\s+list)').hasMatch(rest)) return false;
    if (erster == 'pmset' && !RegExp(r'^pmset\s+-g').hasMatch(rest)) return false;
    if (erster == 'launchctl' && !RegExp(r'^launchctl\s+(list|print)').hasMatch(rest)) return false;
    if (erster == 'systemctl' && !RegExp(r'^systemctl\s+(status|list-units|is-active|is-enabled)').hasMatch(rest)) return false;
    if (erster == 'softwareupdate' && !RegExp(r'^softwareupdate\s+(-l|--list|--history)').hasMatch(rest)) return false;
    if (erster == 'tmutil' && !RegExp(r'^tmutil\s+(status|listbackups|latestbackup|destinationinfo)').hasMatch(rest)) return false;
    if (erster == 'fdesetup' && !RegExp(r'^fdesetup\s+(status|isactive|list)').hasMatch(rest)) return false;
    if (erster == 'profiles' && !RegExp(r'^profiles\s+(list|show|status)').hasMatch(rest)) return false;
    if (erster == 'log' && !RegExp(r'^log\s+show\b').hasMatch(rest)) return false;
    if (erster == 'ping' && !RegExp(r'\s-c\s*\d').hasMatch(rest)) return false;
    if (erster == 'find' && RegExp(r'-(delete|exec|ok)').hasMatch(rest)) return false;
    return true;
  }
}

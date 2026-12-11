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

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../consts.dart';
import '../models/platform_model.dart';
import '../models/terminal_model.dart';

const kPilotKeyOption = 'rp-gemini-key';
const kPilotModelOption = 'rp-gemini-model';
const kPilotDefaultModel = 'gemini-flash-latest';

enum PilotRolle { nutzer, pilot, befehl, vorschlag, hinweis }

enum VorschlagStatus { offen, uebernommen, erledigt, abgelehnt, ausgefuehrt }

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
  final TerminalModel term;
  final List<PilotNachricht> nachrichten = [];
  final List<Map<String, dynamic>> _verlauf = []; // Gemini-"contents"
  bool denkt = false;
  bool _abbrechen = false;

  final StringBuffer _mitschnitt = StringBuffer();
  late final void Function(String) _tap;

  PilotAgent(this.term) {
    _tap = (t) {
      _mitschnitt.write(t);
      if (_mitschnitt.length > 400000) {
        final s = _mitschnitt.toString();
        _mitschnitt
          ..clear()
          ..write(s.substring(s.length - 200000));
      }
    };
    term.outputTaps.add(_tap);
  }

  @override
  void dispose() {
    term.outputTaps.remove(_tap);
    super.dispose();
  }

  bool _sudoBereit = false;

  String get plattform => term.parent.ffiModel.pi.platform;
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
        n._antwort!.complete({'ergebnis': 'Vom Admin abgebrochen.'});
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
  Future<void> frage(String text) async {
    if (text.trim().isEmpty || denkt) return;
    if (schluessel.isEmpty) {
      nachrichten.add(PilotNachricht(PilotRolle.hinweis,
          text: 'Bitte zuerst den Gemini-API-Schlüssel in den Einstellungen (Zahnrad) eintragen.'));
      notifyListeners();
      return;
    }
    _abbrechen = false;
    nachrichten.add(PilotNachricht(PilotRolle.nutzer, text: text));
    _verlauf.add({
      'role': 'user',
      'parts': [
        {'text': text}
      ]
    });
    denkt = true;
    notifyListeners();
    try {
      for (var schritt = 0; schritt < 25 && !_abbrechen; schritt++) {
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
        _verlauf.add({'role': 'user', 'parts': antworten});
      }
    } catch (e) {
      nachrichten.add(PilotNachricht(PilotRolle.hinweis, text: 'Fehler: $e'));
    } finally {
      denkt = false;
      notifyListeners();
    }
  }

  // -------------------------------------------------------------- Werkzeuge
  Future<Map<String, dynamic>> _werkzeug(String name, Map<String, dynamic> args) async {
    final befehl = (args['command'] ?? '').toString().trim();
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
    if (n.status != VorschlagStatus.offen) return;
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
        {'functionDeclarations': _werkzeuge}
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
Ein IT-Admin ist per Fern-Terminal mit dem Rechner eines Kunden verbunden. Betriebssystem des Kunden: $plattform.
Shell: ${istWindows ? 'PowerShell' : 'bash/zsh'}.

Arbeitsweise:
1. Analysiere zuerst gründlich mit run_diagnostic. Nutze nur LESENDE Befehle (z. B. ${istWindows ? 'Get-NetIPConfiguration, ipconfig /all, gpresult /r, Get-WinEvent, Get-Service, Get-ItemProperty auf Registry-Pfade, dsregcmd /status, Test-NetConnection, Resolve-DnsName' : 'ifconfig, networksetup -getinfo, scutil --dns, system_profiler, log show --last 10m, ps, df -h, defaults read'}).
   Ein Befehl pro Aufruf, ohne Umleitungen in Dateien, ohne interaktive Programme, mit begrenzter Ausgabe (z. B. -MaxEvents 30, Select-Object -First 30).
2. Erkläre dem Admin knapp auf Deutsch, was du gefunden hast und was die Ursache ist.
3. Änderungen (Richtlinien, Registry, Dienste, Netzwerk, Installationen, Löschen) NIE über run_diagnostic, sondern nur mit propose_change:
   genau ein Befehl, verständliche Erklärung, Risiko und wie man es rückgängig macht. Der Admin gibt mit einem Klick frei, dann wird der Befehl ausgeführt und du bekommst die Ausgabe.
   Befehle müssen ohne Rückfragen durchlaufen (z. B. dnf -y, apt-get -y, Confirm:\$false). ${istWindows ? 'Admin-Rechte hat das Terminal nur, wenn es als Administrator läuft.' : 'Für Admin-Rechte nutze sudo. Hat der Kunde sein Kennwort freigegeben, läuft sudo ohne Abfrage durch.'}
4. Frage nie nach Passwörtern und gib keine aus. Bleib beim Problem des Admins.
Antworte kurz, sachlich, in ganzen Sätzen.''';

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

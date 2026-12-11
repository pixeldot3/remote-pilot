// Remote Pilot – Pilot sieht und bedient den Bildschirm der Fernsitzung.
//
// Bilder: RustDesk-Screenshot der Gegenstelle (frisches Vollbild, ohne Speichern-Dialog),
// verkleinert auf höchstens 1280 px Breite. Koordinaten kommen von Gemini normiert auf
// 0–1000 und werden auf das Rechteck des angezeigten Bildschirms umgerechnet.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import '../common.dart';
import '../consts.dart';
import '../models/model.dart';
import '../models/platform_model.dart';

class PilotBildschirm {
  final FFI ffi;
  PilotBildschirm(this.ffi);

  static final Map<String, Completer<String>> _wartend = {};

  String get plattform => ffi.ffiModel.pi.platform;

  /// Hook aus FfiModel._handleScreenshot: true = Pilot hat das Bild übernommen.
  static bool uebernehmeScreenshot(SessionID sessionId, Map<String, dynamic> evt) {
    final c = _wartend.remove(sessionId.toString());
    if (c == null || c.isCompleted) return false;
    final msg = (evt['msg'] ?? '').toString();
    if (msg.isNotEmpty) {
      c.completeError(msg);
      return true;
    }
    final pfad =
        '${Directory.systemTemp.path}${Platform.pathSeparator}rp_pilot_${DateTime.now().microsecondsSinceEpoch}.png';
    bind.sessionHandleScreenshot(sessionId: sessionId, action: '0:$pfad').then((fehler) {
      if (fehler.isNotEmpty) {
        c.completeError(fehler);
      } else {
        c.complete(pfad);
      }
    });
    return true;
  }

  int get _anzeige {
    final d = ffi.ffiModel.pi.currentDisplay;
    return d == kAllDisplayValue ? 0 : d;
  }

  /// Frisches Bild als PNG (Base64), höchstens [maxBreite] Pixel breit.
  Future<String> bild({int maxBreite = 1280}) async {
    if (ffi.ffiModel.pi.currentDisplay == kAllDisplayValue) {
      throw 'Bitte in der Sitzung einen einzelnen Bildschirm anzeigen (nicht „Alle Bildschirme“).';
    }
    final c = Completer<String>();
    _wartend[ffi.sessionId.toString()] = c;
    bind.sessionTakeScreenshot(sessionId: ffi.sessionId, display: _anzeige);
    final pfad = await c.future.timeout(const Duration(seconds: 15), onTimeout: () {
      _wartend.remove(ffi.sessionId.toString());
      throw 'Kein Bild von der Gegenstelle erhalten.';
    });
    final datei = File(pfad);
    try {
      final roh = await datei.readAsBytes();
      final probe = await ui.instantiateImageCodec(roh);
      final original = (await probe.getNextFrame()).image;
      final breite = min(original.width, maxBreite);
      original.dispose();
      final codec = await ui.instantiateImageCodec(roh, targetWidth: breite);
      final img = (await codec.getNextFrame()).image;
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (png == null) throw 'Bild konnte nicht umgewandelt werden.';
      return base64Encode(png.buffer.asUint8List());
    } finally {
      datei.delete().catchError((_) => datei);
    }
  }

  ui.Rect? get _rechteck => ffi.ffiModel.rect;

  (int, int)? _punkt(num x, num y) {
    final r = _rechteck;
    if (r == null || r.width <= 0 || r.height <= 0) return null;
    final nx = x.clamp(0, 1000) / 1000.0, ny = y.clamp(0, 1000) / 1000.0;
    return ((r.left + nx * (r.width - 1)).round(), (r.top + ny * (r.height - 1)).round());
  }

  Future<void> _maus(Map<String, String> m) =>
      bind.sessionSendMouse(sessionId: ffi.sessionId, msg: jsonEncode(m));

  Future<bool> klicken(num x, num y, {String taste = 'left', bool doppelt = false}) async {
    final p = _punkt(x, y);
    if (p == null) return false;
    final xs = '${p.$1}', ys = '${p.$2}';
    await _maus({'x': xs, 'y': ys});
    await Future.delayed(const Duration(milliseconds: 80));
    for (var i = 0; i < (doppelt ? 2 : 1); i++) {
      await _maus({'type': 'down', 'buttons': taste, 'x': xs, 'y': ys});
      await Future.delayed(const Duration(milliseconds: 40));
      await _maus({'type': 'up', 'buttons': taste, 'x': xs, 'y': ys});
      await Future.delayed(const Duration(milliseconds: 90));
    }
    return true;
  }

  Future<bool> ziehen(num x1, num y1, num x2, num y2) async {
    final a = _punkt(x1, y1), b = _punkt(x2, y2);
    if (a == null || b == null) return false;
    await _maus({'x': '${a.$1}', 'y': '${a.$2}'});
    await Future.delayed(const Duration(milliseconds: 80));
    await _maus({'type': 'down', 'buttons': 'left', 'x': '${a.$1}', 'y': '${a.$2}'});
    for (var i = 1; i <= 12; i++) {
      final x = a.$1 + (b.$1 - a.$1) * i ~/ 12, y = a.$2 + (b.$2 - a.$2) * i ~/ 12;
      await _maus({'x': '$x', 'y': '$y', 'buttons': 'left'});
      await Future.delayed(const Duration(milliseconds: 25));
    }
    await _maus({'type': 'up', 'buttons': 'left', 'x': '${b.$1}', 'y': '${b.$2}'});
    return true;
  }

  Future<bool> scrollen(num x, num y, {bool runter = true, int schritte = 3}) async {
    final p = _punkt(x, y);
    if (p == null) return false;
    await _maus({'x': '${p.$1}', 'y': '${p.$2}'});
    for (var i = 0; i < schritte.clamp(1, 20); i++) {
      await _maus({'type': 'wheel', 'x': '0', 'y': runter ? '-1' : '1'});
      await Future.delayed(const Duration(milliseconds: 40));
    }
    return true;
  }

  Future<void> tippen(String text) async {
    // In kleinen Stücken, damit lange Texte nicht verschluckt werden.
    for (var i = 0; i < text.length; i += 40) {
      bind.sessionInputString(sessionId: ffi.sessionId, value: text.substring(i, min(i + 40, text.length)));
      await Future.delayed(const Duration(milliseconds: 60));
    }
  }

  static const _tasten = {
    'enter': 'VK_RETURN', 'return': 'VK_RETURN', 'tab': 'VK_TAB', 'escape': 'VK_ESCAPE', 'esc': 'VK_ESCAPE',
    'backspace': 'VK_BACK', 'delete': 'VK_DELETE', 'entf': 'VK_DELETE', 'space': 'VK_SPACE', 'leertaste': 'VK_SPACE',
    'up': 'VK_UP', 'down': 'VK_DOWN', 'left': 'VK_LEFT', 'right': 'VK_RIGHT', 'home': 'VK_HOME', 'end': 'VK_END',
    'pageup': 'VK_PRIOR', 'pagedown': 'VK_NEXT', 'insert': 'VK_INSERT', 'win': 'Meta', 'super': 'Meta', 'meta': 'Meta',
    'menu': 'Apps', 'printscreen': 'VK_SNAPSHOT',
  };

  /// Taste mit Umschaltern, z. B. „ctrl+shift+escape“, „win+r“, „alt+f4“, „cmd+space“.
  Future<bool> taste(String kombi) async {
    final teile = kombi.toLowerCase().split('+').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (teile.isEmpty) return false;
    var ctrl = false, alt = false, shift = false, cmd = false;
    for (final t in teile.take(teile.length - 1)) {
      switch (t) {
        case 'ctrl' || 'strg' || 'control':
          ctrl = true;
        case 'alt' || 'option':
          alt = true;
        case 'shift' || 'umschalt':
          shift = true;
        case 'cmd' || 'command' || 'win' || 'super' || 'meta':
          cmd = true;
        default:
          return false;
      }
    }
    final h = teile.last;
    String? name = _tasten[h];
    if (name == null && RegExp(r'^f([1-9]|1[0-2])$').hasMatch(h)) name = 'VK_${h.toUpperCase()}';
    if (name == null && RegExp(r'^[a-z0-9]$').hasMatch(h)) name = 'VK_${h.toUpperCase()}';
    if (name == null) return false;
    // Nur „win“ allein: Meta-Taste ohne Umschalter drücken.
    if (name == 'Meta' && !ctrl && !alt && !shift && !cmd) {
      bind.sessionInputKey(
          sessionId: ffi.sessionId, name: 'Meta', down: false, press: true, alt: false, ctrl: false, shift: false, command: false);
      return true;
    }
    bind.sessionInputKey(
        sessionId: ffi.sessionId, name: name, down: false, press: true, alt: alt, ctrl: ctrl, shift: shift, command: cmd);
    return true;
  }
}

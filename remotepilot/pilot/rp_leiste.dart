// Remote Pilot – Sitzungsleiste oben in der Fernsitzung: dunkles Glas, beschriftete Knöpfe,
// einheitliche Symbole. Eingehängt in _IconMenuButton/_IconSubmenuButton von remote_toolbar.dart;
// Knöpfe ohne Eintrag hier (z. B. in Untermenüs) bleiben wie im Original.

import 'package:flutter/material.dart';

const _cyan = Color(0xFF2FC1FF);
const kRpLeistenFarbe = Color(0xE6161B22);

const _texte = {
  'Pilot': 'Pilot',
  'Pin Toolbar': 'Anheften',
  'Unpin Toolbar': 'Angeheftet',
  'Mobile Actions': 'Handy',
  'Select Monitor': 'Monitore',
  'Control Actions': 'Aktionen',
  'Display Settings': 'Ansicht',
  'Keyboard Settings': 'Tastatur',
  'Chat': 'Chat',
  'Voice call': 'Anruf',
  'Waiting': 'Wählt …',
  'Start session recording': 'Aufnehmen',
  'Stop session recording': 'Stoppen',
  'Close': 'Beenden',
};

const _symbole = {
  'Pilot': Icons.auto_awesome,
  'Pin Toolbar': Icons.push_pin_outlined,
  'Unpin Toolbar': Icons.push_pin,
  'Mobile Actions': Icons.smartphone_rounded,
  'Select Monitor': Icons.monitor_rounded,
  'Control Actions': Icons.bolt_rounded,
  'Display Settings': Icons.tune_rounded,
  'Keyboard Settings': Icons.keyboard_alt_outlined,
  'Chat': Icons.chat_bubble_outline_rounded,
  'Voice call': Icons.call_rounded,
  'Waiting': Icons.phone_in_talk_rounded,
  'Start session recording': Icons.fiber_manual_record_rounded,
  'Stop session recording': Icons.stop_circle_outlined,
  'Close': Icons.close_rounded,
};

String? rpLeistenText(String tooltip) => _texte[tooltip];
double rpKnopfBreite(String tooltip, double? breite) => _texte.containsKey(tooltip) ? 62 : (breite ?? 32);
double rpKnopfHoehe(String tooltip) => _texte.containsKey(tooltip) ? 50 : 32;

/// Ersetzt die farbige Kachel eines Leistenknopfs durch Symbol + Beschriftung.
Widget rpLeistenKachel({
  required String tooltip,
  required bool hover,
  required Color farbe,
  required Widget original,
}) {
  final text = _texte[tooltip];
  if (text == null) return original;
  final pilot = tooltip == 'Pilot';
  final warnung = tooltip == 'Close' ||
      tooltip == 'Stop session recording' ||
      tooltip == 'Waiting' ||
      farbe == Colors.redAccent ||
      farbe == Colors.red;
  final aktiv = tooltip == 'Unpin Toolbar';
  final vorne = warnung && !pilot ? const Color(0xFFFF6B6B) : Colors.white;
  return AnimatedContainer(
    duration: const Duration(milliseconds: 120),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      gradient: pilot
          ? LinearGradient(colors: hover ? const [Color(0xFF5BD0FF), _cyan] : const [_cyan, Color(0xFF1A8CF0)])
          : null,
      color: pilot
          ? null
          : hover
              ? (warnung ? const Color(0x33FF4D4F) : Colors.white.withOpacity(0.12))
              : aktiv
                  ? Colors.white.withOpacity(0.08)
                  : Colors.transparent,
    ),
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(_symbole[tooltip], size: 20, color: vorne.withOpacity(hover || pilot ? 1 : 0.88)),
      const SizedBox(height: 3),
      Text(text,
          maxLines: 1,
          overflow: TextOverflow.fade,
          softWrap: false,
          style: TextStyle(
              fontSize: 10.5,
              height: 1.1,
              fontWeight: pilot ? FontWeight.w700 : FontWeight.w500,
              color: vorne.withOpacity(hover || pilot ? 1 : 0.8))),
    ]),
  );
}

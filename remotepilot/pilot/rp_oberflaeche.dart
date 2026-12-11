// Remote Pilot – kleine Oberflächen-Bausteine: Fußzeile (Hell/Dunkel + Trendtreiber),
// Einführung beim ersten Verbinden, Fenstergröße beim ersten Start.

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';
import 'package:window_size/window_size.dart' as window_size;

import '../common.dart';
import '../models/platform_model.dart';

const kRpEinfuehrungOption = 'rp-einfuehrung-gesehen';
const kRpTrendtreiberUrl = 'https://www.trendtreiber.de/?utm_source=remotepilot&utm_medium=app';

/// Erster Start: Fenster passend zu Bildschirm und Skalierung (statt fester 1280×720).
Future<void> rpErsteFenstergroesse() async {
  try {
    final screens = await window_size.getScreenList();
    if (screens.isEmpty) return;
    final s = (await window_size.getWindowInfo()).screen ?? screens.first;
    // Windows liefert physische Pixel, macOS/Linux bereits logische.
    final f = isWindows && s.scaleFactor > 0 ? s.scaleFactor : 1.0;
    final w = s.visibleFrame.width / f, h = s.visibleFrame.height / f;
    final breite = (w * 0.62).clamp(760.0, 1280.0).clamp(0.0, w * 0.95).toDouble();
    final hoehe = (h * 0.72).clamp(540.0, 860.0).clamp(0.0, h * 0.92).toDouble();
    await windowManager.setSize(Size(breite, hoehe));
    await windowManager.center();
  } catch (e) {
    debugPrint('Remote Pilot: Fenstergröße beim ersten Start: $e');
  }
}

/// Hell → Dunkel → Automatisch (folgt dem Desktop des Nutzers).
class RpThemeUmschalter extends StatefulWidget {
  final double groesse;
  const RpThemeUmschalter({Key? key, this.groesse = 18}) : super(key: key);

  @override
  State<RpThemeUmschalter> createState() => _RpThemeUmschalterState();
}

class _RpThemeUmschalterState extends State<RpThemeUmschalter> {
  @override
  Widget build(BuildContext context) {
    final p = MyTheme.getThemeModePreference();
    final (IconData icon, String tip, ThemeMode naechster) = switch (p) {
      ThemeMode.system => (Icons.brightness_auto_rounded, 'Automatisch wie der Desktop – klicken für Hell', ThemeMode.light),
      ThemeMode.light => (Icons.light_mode_rounded, 'Hell – klicken für Dunkel', ThemeMode.dark),
      ThemeMode.dark => (Icons.dark_mode_rounded, 'Dunkel – klicken für Automatisch', ThemeMode.system),
    };
    return Tooltip(
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () async {
          await MyTheme.changeDarkMode(naechster);
          if (mounted) setState(() {});
        },
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: widget.groesse, color: Colors.grey.withOpacity(0.8)),
        ),
      ),
    );
  }
}

/// Fußzeile der Startseite: Umschalter + dezenter Hinweis auf Trendtreiber.
class RpFussleiste extends StatelessWidget {
  const RpFussleiste({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Row(children: [
        const RpThemeUmschalter(),
        const SizedBox(width: 2),
        Expanded(child: RpTrendtreiberZeile()),
      ]),
    );
  }
}

class RpTrendtreiberZeile extends StatelessWidget {
  final TextAlign ausrichtung;
  const RpTrendtreiberZeile({Key? key, this.ausrichtung = TextAlign.left}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => launchUrl(Uri.parse(kRpTrendtreiberUrl)),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: 'Ein Werkzeug von ', style: TextStyle(color: Colors.grey.withOpacity(0.75))),
          const TextSpan(text: 'Trendtreiber', style: TextStyle(color: Color(0xFF2FC1FF), fontWeight: FontWeight.w600)),
          TextSpan(text: ' · IT-Service & Websites', style: TextStyle(color: Colors.grey.withOpacity(0.75))),
        ]),
        textAlign: ausrichtung,
        style: const TextStyle(fontSize: 10.5),
        maxLines: 2,
      ),
    );
  }
}

/// Kurze Einführung beim ersten Verbinden (Techniker-Seite), danach nie wieder.
void rpEinfuehrungZeigen(BuildContext context) {
  if (bind.mainGetLocalOption(key: kRpEinfuehrungOption) == 'Y') return;
  Future.delayed(const Duration(seconds: 2), () {
    if (!context.mounted) return;
    bind.mainSetLocalOption(key: kRpEinfuehrungOption, value: 'Y');
    showDialog(context: context, builder: (c) => const RpEinfuehrung());
  });
}

class RpEinfuehrung extends StatelessWidget {
  const RpEinfuehrung({Key? key}) : super(key: key);

  Widget _punkt(BuildContext c, IconData i, String titel, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
                color: const Color(0xFF2FC1FF).withOpacity(0.14), borderRadius: BorderRadius.circular(10)),
            child: Icon(i, size: 18, color: const Color(0xFF2FC1FF)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titel, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              const SizedBox(height: 2),
              Text(text, style: TextStyle(fontSize: 12.5, height: 1.35, color: Theme.of(c).hintColor)),
            ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text('Verbunden – das kannst du jetzt tun'),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _punkt(context, Icons.mouse_outlined, 'Bildschirm steuern',
              'Maus und Tastatur wirken direkt auf dem Rechner deines Kunden.'),
          _punkt(context, Icons.auto_awesome, 'Pilot die Arbeit machen lassen',
              'Die Lasche „Pilot“ am linken Rand öffnet deine Pilot-Leiste – nur du siehst sie. Sag Pilot, was zu tun ist: Er sieht den Bildschirm, öffnet Menüs, Einstellungen und Ordner und nutzt nebenbei das Terminal.'),
          _punkt(context, Icons.verified_user_outlined, 'Nichts ohne deine Zustimmung',
              'Pilot sieht hin und liest selbst. Bevor er klickt, tippt oder einen Befehl ändert, fragt er dich – ein Klick gibt frei, „Stopp“ hält ihn an.'),
          _punkt(context, Icons.key_outlined, 'Schlüssel und Kennwort bleiben, wo sie hingehören',
              'Deinen Gemini-Schlüssel trägst du einmal in Pilot ein, er bleibt auf deinem Rechner. Dein Kunde kann sein Admin-Kennwort in seinem Fenster freigeben – es verlässt seinen Rechner nie.'),
        ]),
      ),
      actions: [
        FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Verstanden')),
      ],
    );
  }
}

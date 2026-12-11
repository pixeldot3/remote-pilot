// Remote Pilot – Kunden-Fenster: Admin-Rechte für diese Sitzung freigeben.
//
// Das Kennwort bleibt auf diesem Rechner. Es wird nur an sudo geliefert, wenn der Techniker
// oder Pilot einen Admin-Befehl ausführt. Sitzungsende oder „Zurückziehen“ löscht es.

import 'package:flutter/material.dart';

import '../models/platform_model.dart';

class PilotAdminFreigabe extends StatefulWidget {
  const PilotAdminFreigabe({Key? key}) : super(key: key);

  @override
  State<PilotAdminFreigabe> createState() => _PilotAdminFreigabeState();
}

class _PilotAdminFreigabeState extends State<PilotAdminFreigabe> {
  final _feld = TextEditingController();
  bool _aktiv = false;
  bool _fehler = false;

  @override
  void initState() {
    super.initState();
    _aktiv = bind.cmPilotSudoActive();
  }

  @override
  void dispose() {
    _feld.clear();
    _feld.dispose();
    super.dispose();
  }

  void _freigeben() {
    final k = _feld.text;
    if (k.isEmpty) return;
    final ok = bind.cmPilotSudoSet(password: k);
    _feld.clear();
    setState(() {
      _aktiv = ok;
      _fehler = !ok;
    });
  }

  void _zurueckziehen() {
    bind.cmPilotSudoClear();
    setState(() => _aktiv = false);
  }

  @override
  Widget build(BuildContext context) {
    final dunkel = Theme.of(context).brightness == Brightness.dark;
    final text = dunkel ? Colors.white70 : Colors.black87;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: (dunkel ? Colors.white : Colors.black).withOpacity(0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: (dunkel ? Colors.white : Colors.black).withOpacity(0.08)),
      ),
      child: _aktiv
          ? Row(children: [
              const Icon(Icons.verified_user_rounded, size: 18, color: Color(0xFF17C964)),
              const SizedBox(width: 8),
              Expanded(
                  child: Text('Admin-Rechte für diese Sitzung freigegeben.',
                      style: TextStyle(fontSize: 12, color: text))),
              TextButton(onPressed: _zurueckziehen, child: const Text('Zurückziehen')),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.admin_panel_settings_outlined, size: 18, color: Color(0xFF2FC1FF)),
                const SizedBox(width: 8),
                Expanded(
                    child: Text('Admin-Rechte freigeben (optional)',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: text))),
              ]),
              const SizedBox(height: 4),
              Text(
                  'Mit Ihrem Anmeldekennwort kann der Techniker Einstellungen ändern, ohne Sie jedes Mal zu fragen. '
                  'Das Kennwort bleibt auf diesem Rechner und wird mit dem Ende der Sitzung gelöscht.',
                  style: TextStyle(fontSize: 11, color: text.withOpacity(0.75))),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: SizedBox(
                    height: 34,
                    child: TextField(
                      controller: _feld,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      onSubmitted: (_) => _freigeben(),
                      style: const TextStyle(fontSize: 13),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Kennwort',
                        errorText: _fehler ? 'Freigabe nicht möglich' : null,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                FilledButton(onPressed: _freigeben, child: const Text('Freigeben')),
              ]),
            ]),
    );
  }
}

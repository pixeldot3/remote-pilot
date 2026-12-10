#!/bin/sh
# Wendet alle Remote-Pilot-Anpassungen auf den RustDesk-Code in app/ an (wiederholbar).
set -e
cd "$(dirname "$0")/../.."
python3 remotepilot/werkzeug/rebrand.py
python3 remotepilot/werkzeug/design.py
python3 remotepilot/werkzeug/pilot_einbauen.py
echo "Fertig. Jetzt bauen (siehe HANDOFF.md)."

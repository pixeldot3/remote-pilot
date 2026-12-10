#!/bin/sh
# Testet istNurLesend() aus pilot_agent.dart (automatisch nach JS übertragen). Braucht Node.
cd "$(dirname "$0")"
node port.mjs ../pilot_agent.dart && node test.mjs; s=$?; rm -f lese.mjs; exit $s

#!/bin/bash
# Click through the installer in the running test VM (1280x800 screen) up to the Summary page,
# using real mouse clicks and typing. Pass --install to also tick the confirmation and click Install.
# Screenshots of each page go to run/shots/.
set -euo pipefail
cd "$(dirname "$0")"
V="python3 vmctl.py"
mkdir -p run/shots
shot() { $V shot "run/shots/$1.png" >/dev/null; }
next() { $V click 1165 717; sleep 1.2; }

shot 0-welcome;  $V click 1140 717; sleep 1.2          # Get started
shot 1-language; next                                   # keep English (US) / us
$V click 600 196; $V type "algiers"; sleep 1            # time zone search
$V click 795 266; sleep 0.3
shot 2-timezone; next
$V click 795 278; sleep 0.3                             # first (only) disk
shot 3-disk;     next
$V click 795 196; $V type "Test User"                   # name -> username test, host test-pc
$V click 637 422; $V type "Ulmaria-Test-1"
$V click 955 422; $V type "Ulmaria-Test-1"
shot 4-account;  next
shot 5-extras;   next
shot 6-summary
if [[ ${1:-} == --install ]]; then
  $V click 486 591; sleep 0.3                           # "I understand, erase this disk"
  $V click 1160 717                                     # Install
  sleep 5; shot 7-installing
fi

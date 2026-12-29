#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The active window passes to a helper window of the program and back 1.5 s
# after the activation, when the bar already shows the menu.  The user needs
# the bar to stay as it is meanwhile (it once did not; S03 turned out to be the
# stand-in's fault, not Menu's).
# QUIRKS: S03, Q033, Q038; check-dbusmenu-client.sh, case focus-juggle.
. "$(dirname "$0")/../lib.sh"
record start
client dbusmenu-client --focus-juggle --juggle-delay 1500
activate_until "$CLIENT_PID" windowMenus
wait_title View
wait_for 15 grep -q '^juggle end' "$CLIENT_LOG"
wait_shows windowMenus
record shown
no_flicker() {
  [ -z "$(states_after_first windowMenus)" ]
}
expect "menu shown again after the juggling" is_shows windowMenus
expect "no state change while the focus is away" no_flicker

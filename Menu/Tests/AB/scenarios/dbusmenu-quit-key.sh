#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A DBusMenu program's Quit, moved out of File into the menu named after
# it, keeps its key: Alt-Q (Command-Q, the program's Control-Q) reaches
# the program as Event "clicked" for its own Quit item (id 13).
# QUIRKS: Q285 (moved, keeps its key and action), Q232 (Control shown as
# Command), Q142 (the click), Q243 (Command as Alt).
. "$(dirname "$0")/../lib.sh"
record start
client dbusmenu-client
activate_until "$CLIENT_PID" windowMenus
wait_title View
record shown
clicked() {
  grep -q '^activated 13$' "$CLIENT_LOG"
}
xdotool key alt+q
wait_for 10 clicked
record after
expect "the moved Quit is in the application menu" in_menu "Dbusmenu Client" "Quit Dbusmenu Client"
expect "Alt-Q clicked the program's Quit" clicked

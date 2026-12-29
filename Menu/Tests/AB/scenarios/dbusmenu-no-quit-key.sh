#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A DBusMenu program without a Quit (Chromium's menus): the Quit Menu adds
# takes Command-Q, and Alt-Q closes the program's window as its close
# button would; the program ends and the bar goes back to the system menu.
# QUIRKS: Q266 (the added Quit), Q273 (with the key), Q281 (a close request).
. "$(dirname "$0")/../lib.sh"
record start
client dbusmenu-client --no-quit
activate_until "$CLIENT_PID" windowMenus
wait_title View
record shown
expect "Menu adds Quit" in_menu "Dbusmenu Client" "Quit Dbusmenu Client"
gone() {
  ! alive "$CLIENT_PID"
}
xdotool key alt+q
wait_for 10 gone
wait_shows systemMenuOnly 10
record after
expect "Alt-Q quit the program" gone
expect "the bar went back to the system menu" is_shows systemMenuOnly

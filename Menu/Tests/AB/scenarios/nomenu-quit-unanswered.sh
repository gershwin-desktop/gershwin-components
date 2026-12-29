#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A program without menus that does not answer its close request: Quit
# (Alt-Q, the added menu's key) asks its window to close as the close
# button would, and kills nothing; the program stays, its added menu with
# Quit stays on the bar, and a second Quit asks again (Force Quit ends it).
# QUIRKS: Q281 (a close request, never a kill), Q288 (the key while the
# program is in front).
. "$(dirname "$0")/../lib.sh"
record start
client nomenu-client --ignore-close
activate_until "$CLIENT_PID" addedMenu
record shown
asked() {
  [ "$(grep -c '^close ignored$' "$CLIENT_LOG")" -ge "$1" ]
}
xdotool key alt+q
wait_for 10 asked 1
xdotool key alt+q
wait_for 10 asked 2
record after
expect "Quit asked the program to close" asked 1
expect "a second Quit asked again" asked 2
expect "the program was not killed" alive "$CLIENT_PID"
expect "the bar still shows its added menu" is_shows addedMenu
expect "with Quit" has_title "Quit Nomenu"

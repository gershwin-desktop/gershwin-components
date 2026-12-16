#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A GNUstep program that closes its only window keeps its application menus
# in the bar.
# QUIRKS: Q008, Q024, Q115 (windowless programs); check-gs-client.sh case 5.
. "$(dirname "$0")/../lib.sh"
record start
client gs-client -windowless YES
# Menu shows the application menus before the window exists and again after
# it closed; the state in between is windowMenus.  Wait for the window to go.
no_window_left() {
  [ -z "$(xdotool search --onlyvisible --pid "$CLIENT_PID" 2> /dev/null)" ]
}
wait_for 15 no_window_left
wait_shows applicationMenus 20
wait_title File
record shown
no_window() {
  [ "$("$inspect" snapshot | sed -n 's/^  "window" *: *\([0-9]*\),*$/\1/p')" = 0 ]
}
expect "bar shows the application menus" is_shows applicationMenus
expect "no window" no_window
expect "Quit item" has_title "Quit gs-client"

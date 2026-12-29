#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Command-Q of a GNUstep program without a window: no window of its has
# the keyboard, so Menu's grab takes Alt-Q and chooses the program's own
# Quit over its protocol; the program quits and the bar goes back to the
# system menu.
# QUIRKS: Q223, Q224 (windowless programs' keys), Q226 (activation by
# token), Q243 (Command as Alt).
. "$(dirname "$0")/../lib.sh"
record start
client gs-client -windowless YES
no_window_left() {
  [ -z "$(xdotool search --onlyvisible --pid "$CLIENT_PID" 2> /dev/null)" ]
}
wait_for 15 no_window_left
wait_shows applicationMenus 20
wait_title File
record shown
expect "the program's Quit is on the bar" in_menu gs-client "Quit gs-client"
gone() {
  ! alive "$CLIENT_PID"
}
xdotool key alt+q
wait_for 10 gone
wait_shows systemMenuOnly 10
record after
expect "Alt-Q quit the program through its own Quit" gone
expect "the bar went back to the system menu" is_shows systemMenuOnly

#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Terminal's last window closed, gedit in front, then Terminal chosen in
# the Command-Space search: Terminal comes forward and its menus show
# without a window.
# QUIRKS: Q008, Q016 (a windowless program chosen again), Q024, Q035,
# Q040, Q306 (search returns the focus).  Harness scene 12.
. "$(dirname "$0")/../lib.sh"
needs Terminal gedit
record start
program Terminal
wait_window Terminal
t=$WINDOW
program gedit
wait_window gedit
ge=$WINDOW
# gedit, started last, has taken the focus before Terminal is brought
# forward: else the window manager can focus it late, after Terminal.
focus_until "$ge" addedMenu 30
focus_until "$t" windowMenus 30
wait_for 15 in_menu Terminal Quit
record terminal
xdotool key alt+w
no_terminal_window() {
  [ -z "$(window_by_class Terminal)" ]
}
wait_for 15 no_terminal_window
focus_until "$ge" addedMenu 30
record gedit
before=$(menu_windows)
xdotool key alt+space
wait_for 5 more_menu_windows "$before"
xdotool type --delay 60 Terminal
# The results list opens as one more window of Menu.
wait_for 5 more_menu_windows "$((before + 1))"
xdotool key Return
terminal_menus() {
  is_shows applicationMenus && in_menu Shell "Run Command..."
}
wait_for 15 terminal_menus
adopt Terminal
record windowless
expect "the window is closed" no_terminal_window
expect "Terminal's menus without a window" terminal_menus

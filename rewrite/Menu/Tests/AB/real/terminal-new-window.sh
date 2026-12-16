#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Command-N in Terminal opens a new window, and the bar shows Terminal's
# menus for it.
# QUIRKS: Q005, Q006 (a new window of the same program), Q130.  Harness
# scene 13.
. "$(dirname "$0")/../lib.sh"
needs Terminal
record start
program Terminal
wait_window Terminal
t=$WINDOW
focus_until "$t" windowMenus 30
wait_for 15 in_menu Terminal Quit
record first
xdotool key alt+n
second_window() {
  t2=$(window_by_class Terminal)
  [ -n "$t2" ] && [ "$t2" != "$t" ]
}
wait_for 15 second_window
focus_until "$t2" windowMenus 30
wait_for 15 in_menu Terminal Quit
record second
expect "a second window" test -n "$t2"
expect "the bar is for the new window" bar_window_is "$t2"
expect "Terminal's menus" in_menu Shell "Run Command..."

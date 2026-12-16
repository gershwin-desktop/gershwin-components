#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Terminal (a GNUstep program, its menus through GershwinBehaviors) shows its
# menus, and its application menu opens.
# QUIRKS: Q130 (Terminal shares Menu's atoms), Q274 (no Quit added to a
# GNUstep program).  Harness scenes 02 and 02b.
. "$(dirname "$0")/../lib.sh"
needs Terminal
record start
program Terminal
wait_window Terminal
main=$WINDOW
focus_until "$main" windowMenus 30
wait_for 15 in_menu Terminal Quit
record shown
open_menu 1 appmenu
expect "Terminal's menus" in_menu Shell "Run Command..."
expect "its own Quit" in_menu Terminal Quit
expect "the application menu opened" menu_opened appmenu
expect "the bar is for the window" bar_window_is "$main"

#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Chromium, another program, then Chromium again: its menus come back at
# once (nothing remembers it as a window without menus).
# QUIRKS: Q004, Q017, Q033, Q058, Q223 (the other program's shortcuts go
# away).  Harness scene 14.
. "$(dirname "$0")/../lib.sh"
needs chromium xterm
record start
chromium_program
wait_window Chromium "" 90
c=$WINDOW
focus_until "$c" windowMenus 60
wait_for 30 shows_title_for windowMenus "$c" History
record first
program xterm -geometry 40x10+300+500
wait_window xterm
focus_until "$WINDOW" addedMenu 30
record xterm
focus_until "$c" windowMenus 30
wait_for 15 shows_title_for windowMenus "$c" History
record again
expect "Chromium's menus are back" in_menu File "New window"
expect "the bar is for Chromium" bar_window_is "$c"

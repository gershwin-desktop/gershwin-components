#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Eight rounds over six programs, 70 ms between switches: the bar ends on
# the last program, with its menus, and nothing of the others is left.
# QUIRKS: Q002 (bursts of focus changes), Q003, Q037 (a late wait does not
# take another window's menus), Q041, Q046, Q047.  Harness scene 08.
. "$(dirname "$0")/../lib.sh"
needs gimp Terminal gedit featherpad chromium xterm
record start
program gimp
wait_window gimp "GNU Image" 120
g=$WINDOW
# GIMP opens its welcome dialog last; until it is placed, GIMP's windows
# can cover part of the bar in the grab.
wait_for 60 gimp_welcome_up
program Terminal
wait_window Terminal
t=$WINDOW
program gedit
wait_window gedit
ge=$WINDOW
chromium_program
wait_window Chromium "" 90
c=$WINDOW
program xterm -geometry 40x10+300+500
wait_window xterm
x=$WINDOW
program featherpad
wait_window featherpad
f=$WINDOW
# FeatherPad, started last, has the focus first (else the window manager
# can focus it late, in the middle of what follows).
focus_until "$f" windowMenus 30
# Every program has shown its menus once, so the storm starts from the
# same state in every run.
focus_until "$g" windowMenus 30
wait_for 30 shows_title_for windowMenus "$g" Filters
focus_until "$t" windowMenus 30
focus_until "$ge" addedMenu 30
focus_until "$c" windowMenus 60
wait_for 30 shows_title_for windowMenus "$c" History
focus_until "$x" addedMenu 30
focus_until "$f" windowMenus 30
wait_for 15 shows_title_for windowMenus "$f" Options
record before
round=0
while [ "$round" -lt 8 ]; do
  for w in "$g" "$t" "$ge" "$c" "$x" "$f"; do
    activate_window "$w"
    sleep 0.07
  done
  round=$((round + 1))
done
wait_for 15 shows_title_for windowMenus "$f" Options
record after
expect "the bar is for the last program" bar_window_is "$f"
expect "its menus" in_menu Options "Wrap Lines"
no_other_menus() {
  ! has_title Filters && ! has_title History && ! has_title "Quit XTerm"
}
expect "nothing of the others" no_other_menus

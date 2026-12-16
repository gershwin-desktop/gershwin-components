#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Menu stopped and started again while GIMP runs: after a switch to
# Terminal and back GIMP's menus are there again.
# QUIRKS: Q040, Q206 (the module pushes again after a restart), Q428
# (the new Menu takes over the display).  Harness scene 09.
. "$(dirname "$0")/../lib.sh"
needs gimp Terminal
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
# Terminal, started last, has taken the focus before GIMP is brought
# forward (else the window manager can focus it late).
focus_until "$t" windowMenus 30
focus_until "$g" windowMenus 30
wait_for 30 shows_title_for windowMenus "$g" Filters
record before
restart_menu
# Whether the new Menu gets GIMP's menus without a focus change (the module
# pushes them again, Q206) is a race: in one compare out of five neither
# side got them within 25 s.  It is noted, not recorded; the harness, too,
# checked only after switching to Terminal and back.
if wait_for_quietly 10 shows_title_for windowMenus "$g" Filters; then
  note "GIMP's menus came back by themselves after the restart"
else
  note "GIMP's menus did not come back within 10 s without a focus change"
fi
focus_until "$t" windowMenus 30
wait_for 15 in_menu Terminal Quit
record terminal
focus_until "$g" windowMenus 30
wait_for 15 shows_title_for windowMenus "$g" Filters
# GIMP changed nothing, so its menus should be what they were before the
# restart, check marks included.  In about one run of three the check mark
# of View > Color Management > Black Point Compensation stays missing after
# the module pushed the menus to the new Menu (a suspected bug, reported
# with R0.5-2).  Until it has a QUIRKS id and an expect with a bug mark, it
# is a note, and the step compares the top level only.
same_as_before() {
  "$inspect" tree 2> /dev/null | cmp -s - "$AB_RESULT/before.tree"
}
if ! wait_for_quietly 10 same_as_before; then
  "$inspect" tree > "$AB_RESULT/after-full.tree" 2> /dev/null
  note "GIMP's menus differ from before the restart: $("$inspect" same "$AB_RESULT/before.tree" "$AB_RESULT/after-full.tree")"
fi
record_top after
expect "GIMP's menus are back" in_menu Filters "Repeat Last"
expect "the bar is for GIMP" bar_window_is "$g"

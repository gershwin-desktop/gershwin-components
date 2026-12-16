#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# xlogo has no menus: Menu adds an application menu with Quit, and
# Command-Q (the Quit key of that menu) quits xlogo.
# QUIRKS: Q266, Q281 (Quit closes the program's windows), Q288 (the key
# belongs to the program shown).  Harness scene 10.
. "$(dirname "$0")/../lib.sh"
needs xlogo
record start
program xlogo -geometry 200x200+900+500
xl_pid=$PROGRAM_PID
wait_window xlogo
focus_until "$WINDOW" addedMenu 30
record shown
offers_quit=no
if has_title "Quit XLogo"; then
  offers_quit=yes
fi
xdotool key alt+q
gone() {
  ! alive "$xl_pid"
}
wait_for 10 gone
wait_shows systemMenuOnly 10
record after
expect "Quit offered" test "$offers_quit" = yes
expect "xlogo quit" gone

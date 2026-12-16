#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# gedit, brought forward from another program: what the bar shows 0.3 s
# after the switch (step early, recorded without waiting for the bar to
# settle) and once settled (step shown).  gedit has no menu bar (its menus
# sit in the window's header), so Menu adds its application menu.
# QUIRKS: Q003 (nothing stale mid-switch), Q027, Q031 (name and Quit at
# once), Q187.  Harness scenes 03 and 03b.
. "$(dirname "$0")/../lib.sh"
needs gedit xterm
record start
program gedit
wait_window gedit
gedit_win=$WINDOW
program xterm -geometry 40x10+300+500
wait_window xterm
focus_until "$WINDOW" addedMenu 30
# gedit has registered its window long before; the switch is what counts.
record other
mark=$("$inspect" now)
activate_window "$gedit_win"
while [ "$(ms_since "$mark")" -lt 300 ]; do
  sleep 0.02
done
record_now early
focus_until "$gedit_win" addedMenu 15
record shown
expect "the bar is for gedit" bar_window_is "$gedit_win"
expect "gedit's Quit" has_title "Quit gedit"

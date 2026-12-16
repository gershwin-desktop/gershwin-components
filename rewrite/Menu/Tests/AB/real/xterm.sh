#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# xterm has no menus: Menu adds an application menu named after it, with a
# Quit, and the menu opens.
# QUIRKS: Q266 (added menu with Quit), Q272, Q273 (a terminal without menus
# gets the Quit key), Q278 (the name).  Harness scenes 04 and 04b.
. "$(dirname "$0")/../lib.sh"
needs xterm
record start
program xterm -geometry 40x10+300+500
wait_window xterm
main=$WINDOW
focus_until "$main" addedMenu 30
record shown
open_menu 1 appmenu
expect "the added menu" is_shows addedMenu
expect "it offers Quit" has_title "Quit XTerm"
expect "the menu opened" menu_opened appmenu

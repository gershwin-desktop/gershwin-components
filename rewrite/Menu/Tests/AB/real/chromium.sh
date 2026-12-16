#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Chromium exports its menus over D-Bus (com.canonical.dbusmenu), after its
# window is up; its first menu opens and is filled when it opens.
# QUIRKS: Q138 (Chromium looks for Menu's atoms), Q140 (RegisterWindow),
# Q003, Q033, Q058 (helper windows), Q266 (no Quit of its own).  Harness
# scenes 06 and 06b.
. "$(dirname "$0")/../lib.sh"
needs chromium
record start
chromium_program
wait_window Chromium "" 90
main=$WINDOW
focus_until "$main" windowMenus 60
wait_title History 30
record shown
# Title 1 is the application menu Menu adds (Chromium has no Quit); 2 is
# Chromium's own first menu, File.
open_menu 2 firstmenu
expect "Chromium's menus" in_menu File "New window"
expect "Quit added" has_title "Quit Chromium"
expect "the bar is for the window" bar_window_is "$main"
expect "the menu opened" menu_opened firstmenu

#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# GIMP's main window shows GIMP's menus, through the GTK toolkit module,
# with its Quit moved out of File into a menu named after the program.
# QUIRKS: Q062 (the name GIMP), Q100 (one source, the toolkit module),
# Q285 (Quit moved from File), Q268.  Harness scene 01.
. "$(dirname "$0")/../lib.sh"
needs gimp
record start
program gimp
wait_window gimp "GNU Image" 120
main=$WINDOW
focus_until "$main" windowMenus 30
wait_for 30 shows_title_for windowMenus "$main" Filters
# GIMP opens its welcome dialog last; until it is placed, GIMP's windows
# can cover part of the bar in the grab.
wait_for 30 gimp_welcome_up
focus_until "$main" windowMenus 15
record shown
expect "GIMP's menus" in_menu Filters "Repeat Last"
expect "Quit in the application menu" has_title "Quit GIMP"

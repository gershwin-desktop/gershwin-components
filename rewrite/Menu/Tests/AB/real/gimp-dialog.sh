#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# GIMP's Welcome dialog, focused after another program, keeps GIMP's menus
# in the bar instead of emptying it.
# QUIRKS: Q018, Q026 (a dialog shows its program's menus), Q043, Q060
# (a dialog is recognized).  Harness scene 07.
. "$(dirname "$0")/../lib.sh"
needs gimp xterm
found_dialog() {
  DIALOG=$(window_named '^Welcome to GIMP')
  [ -n "$DIALOG" ]
}
# The bar is for the dialog or for the main window it belongs to (both
# carry GIMP's menus), no longer for xterm.
for_gimp() {
  bar_window_is "$dialog" || bar_window_is "$main"
}
dialog_shows_gimp() {
  for_gimp && has_title Filters
}
record start
program gimp
wait_window gimp "GNU Image" 120
main=$WINDOW
focus_until "$main" windowMenus 30
wait_for 30 shows_title_for windowMenus "$main" Filters
wait_for 30 found_dialog
dialog=$DIALOG
program xterm -geometry 40x10+300+500
wait_window xterm
xt=$WINDOW
focus_until "$xt" addedMenu 30
record other
activate_window "$dialog"
wait_for 15 dialog_shows_gimp
record dialog
expect "GIMP's welcome dialog is up" test -n "$dialog"
expect "GIMP's menus for its dialog" in_menu Filters "Repeat Last"
expect "the bar left xterm" for_gimp

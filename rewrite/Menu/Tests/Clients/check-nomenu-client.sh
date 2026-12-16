#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Runs every switch of nomenu-client against the Menu of a private session
# and checks what the inspector reports.  Build first (gmake here, and in
# ../AB).  Exit 0 when every check holds.
#
#   sh check-nomenu-client.sh    (CHECK_DISPLAY=241, MENU_BINARY=...)

. "$(dirname "$0")/check-common.sh"
client=$here/obj/nomenu-client
[ -x "$client" ] || { echo "check: build nomenu-client first" >&2; exit 2; }

start_session
settle || bad "start: system menu alone" "$(top shows)"

# run_client ARGS...: starts it and reads the window ids it prints.
run_client() {
  "$client" "$@" > "$work/client.log" 2>&1 &
  PID=$!
  pids="$pids $PID"
  wait_for 10 grep -q '^ready' "$work/client.log"
  MAIN=$(sed -n 's/^window //p' "$work/client.log")
  DIALOG=$(sed -n 's/^dialog //p' "$work/client.log")
}
stop_client() {
  kill "$PID" 2> /dev/null
  wait "$PID" 2> /dev/null
  settle || bad "after $1: back to the system menu" "$(top shows)"
}
bar_for() {
  activate "0x$1"
  snap && [ "$(top shows)" = addedMenu ] && [ "$(top window)" = "$(printf '%d' "0x$1")" ]
}
# menu_named NAME: the added menu and its Quit item carry the name.
menu_named() {
  has_title "$1" && has_title "Quit $1"
}

# 1. No switch: the name comes from WM_CLASS.
run_client
wait_for 10 bar_for "$MAIN"
expect "default: Menu adds a menu for the window" bar_for "$MAIN"
expect "default: named after WM_CLASS" menu_named Nomenu
stop_client default

# 2. --class: another class gives another name.
run_client --class Foo-bar --title "Some - Page"
wait_for 10 bar_for "$MAIN"
expect "class: named after the class, not the title" menu_named "Foo Bar"
stop_client class

# 3. --desktop-entry: the Name= of the entry wins over the class.
run_client --class Foo-bar --desktop-entry --desktop-name "Pretty Name"
wait_for 10 bar_for "$MAIN"
expect "desktop-entry: named from the entry" menu_named "Pretty Name"
stop_client desktop-entry

# 4. --no-desktop-entry again: the entry of the run before is gone, the
#    class names it as in 2.
run_client --class Foo-bar --no-desktop-entry
wait_for 10 bar_for "$MAIN"
expect "no-desktop-entry: named after the class again" menu_named "Foo Bar"
stop_client no-desktop-entry

# 5. A class that names no program (java): the executable names it.
run_client --class java --no-desktop-entry
wait_for 10 bar_for "$MAIN"
expect "generic class: named after the executable" menu_named "Nomenu Client"
stop_client generic-class

# 6. --dialog: focus on the transient dialog keeps the program's menu.
run_client --dialog
wait_for 10 bar_for "$DIALOG"
expect "dialog: bar is for the dialog" bar_for "$DIALOG"
expect "dialog: same menu as the main window" menu_named Nomenu
wait_for 10 bar_for "$MAIN"
expect "dialog: bar follows back to the main window" bar_for "$MAIN"
stop_client dialog

# 7. --helper-windows: unmapped and override-redirect helpers change
#    nothing; the bar stays for the main window.
run_client --helper-windows 3
wait_for 10 bar_for "$MAIN"
expect "helper-windows: bar for the main window" bar_for "$MAIN"
expect "helper-windows: named after WM_CLASS" menu_named Nomenu
sleep 1
expect "helper-windows: still the main window a second later" bar_for "$MAIN"
stop_client helper-windows

finish

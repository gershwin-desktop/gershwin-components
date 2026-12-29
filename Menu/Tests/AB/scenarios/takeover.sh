#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A second Menu started on the display takes over: while the session's
# Menu runs, another copy of the Menu under test starts, and then one more.
# Each time exactly one Menu is left, the newer one, and it shows the
# program's menus without a focus change.  A Menu that does not end the one
# before would leave two bars; one that ends itself instead would leave the
# older one.
# QUIRKS: Q428, Q424 (the menus of the program in front at start).
. "$(dirname "$0")/../lib.sh"

# menu_pids: the Menus running in this session (its HOME).
menu_pids() {
  for p in $(pgrep -x Menu); do
    if { tr '\0' '\n' < "/proc/$p/environ"; } 2> /dev/null | grep -qxF "HOME=$HOME"; then
      echo "$p"
    fi
  done
}

# only_menu PID: PID is the one Menu of the session.
only_menu() {
  [ "$(menu_pids | tr '\n' ' ')" = "$1 " ]
}

# take_over: starts the Menu under test as the session starts it (no
# status items, see session.sh) and waits until it is the only Menu and
# shows the program's menus.  The inspector that answers then is the new
# Menu's, since the one it took over from has ended.
take_over() {
  "$AB_MENU_BINARY" -MenuInspectorEnabled YES -GSMenuExtraEnabled '()' \
    >> "$AB_RESULT/takeover.log" 2>&1 &
  TAKER=$!
  AB_PIDS="$AB_PIDS $TAKER"
  wait_for 15 only_menu "$TAKER"
  wait_for 15 shows_title_for windowMenus "$CLIENT_WIN" File
}

record start
client gs-client
activate_until "$CLIENT_PID" windowMenus
wait_title File
record before

take_over
record second
expect "after a second Menu started, it is the only Menu" only_menu "$TAKER"
expect "it shows the program's menus" shows_title_for windowMenus "$CLIENT_WIN" File

take_over
record third
expect "after a third Menu started, it is the only Menu" only_menu "$TAKER"
expect "it shows the program's menus again" shows_title_for windowMenus "$CLIENT_WIN" File

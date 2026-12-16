#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A second Menu started on the display takes over: while the Menu under
# test runs, the other one (the installed old Menu for MenuNext, the
# installed MenuNext for the old Menu) starts, then the Menu under test
# starts again.  Each time exactly one Menu is left, the newer one, and it
# shows the program's menus without a focus change.  Menu and MenuNext
# count as the same program during the A/B period (PLAN); a Menu that
# ends nobody still leaves one bar, since the one it took the display
# from quits.
# QUIRKS: Q428, Q424 (the menus of the program in front at start).
. "$(dirname "$0")/../lib.sh"
apps=/System/Library/CoreServices/Applications
case "$(basename "$AB_MENU_BINARY")" in
  MenuNext) other=$apps/Menu.app/Menu ;;
  *) other=$apps/MenuNext.app/MenuNext ;;
esac
[ -x "$other" ] || skip "the other Menu is not installed: $other"

# menu_pids: the Menus running in this session (its HOME).
menu_pids() {
  for p in $(pgrep -x Menu) $(pgrep -x MenuNext); do
    if { tr '\0' '\n' < "/proc/$p/environ"; } 2> /dev/null | grep -qxF "HOME=$HOME"; then
      echo "$p"
    fi
  done
}

# only_menu PID: PID is the one Menu of the session.
only_menu() {
  [ "$(menu_pids | tr '\n' ' ')" = "$1 " ]
}

# answers_as NAME: the inspector that answers is that Menu's.
answers_as() {
  "$inspect" snapshot 2> /dev/null | grep -q "\"implementation\": \"$1\""
}

# take_over BINARY: starts BINARY as the session starts Menu and waits
# until it is the only Menu and shows the program's menus.
take_over() {
  "$1" -MenuInspectorEnabled YES -GSMenuExtraEnabled '()' >> "$AB_RESULT/takeover.log" 2>&1 &
  TAKER=$!
  AB_PIDS="$AB_PIDS $TAKER"
  case "$(basename "$1")" in
    MenuNext) name=MenuNext ;;
    *) name=Menu ;;
  esac
  wait_for 15 only_menu "$TAKER"
  wait_for 15 answers_as "$name"
  wait_for 15 shows_title_for windowMenus "$CLIENT_WIN" File
}

record start
client gs-client
activate_until "$CLIENT_PID" windowMenus
wait_title File
record before

take_over "$other"
record other
expect "after the other Menu started, it is the only Menu" only_menu "$TAKER"
expect "it shows the program's menus" shows_title_for windowMenus "$CLIENT_WIN" File

take_over "$AB_MENU_BINARY"
record again
expect "after this Menu started again, it is the only Menu" only_menu "$TAKER"
expect "it shows the program's menus again" shows_title_for windowMenus "$CLIENT_WIN" File

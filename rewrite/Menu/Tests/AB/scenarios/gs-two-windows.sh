#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Two windows of one program with one menu; the bar follows the focus.
# QUIRKS: Q045, Q112 (child windows), Q041; check-gs-client.sh case 7.
. "$(dirname "$0")/../lib.sh"
record start
client gs-client -twoWindows YES
first=$CLIENT_WIN
second=
find_second() {
  for w in $(xdotool search --pid "$CLIENT_PID" --name "Stand-in two" 2> /dev/null); do
    if xprop -id "$w" WM_CLASS 2> /dev/null | grep -q '"gs-client", "gs-client"'; then
      second=$w
      return 0
    fi
  done
  return 1
}
wait_for 10 find_second
focus_until "$first" windowMenus
wait_title File
record first
focus_until "$second" windowMenus
record second
expect "bar for the second window" bar_window_is "$second"
expect "second window has the menus" has_title File

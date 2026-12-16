#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A click on the empty desktop (the Workspace's desktop window) shows the
# Workspace's menus, not an empty bar and not the program shown before.
# QUIRKS: Q024, Q025 (the desktop), Q061 (the desktop window is
# recognized).  Harness scene 11.
. "$(dirname "$0")/../lib.sh"
needs Workspace Terminal
found_desktop() {
  DESKTOP=
  for w in $(xdotool search --onlyvisible --name . 2> /dev/null); do
    if xprop -id "$w" _NET_WM_WINDOW_TYPE 2> /dev/null | grep -q _NET_WM_WINDOW_TYPE_DESKTOP; then
      DESKTOP=$w
    fi
  done
  [ -n "$DESKTOP" ]
}
not_terminal() {
  ! in_menu Shell "Run Command..."
}
record start
program Workspace
wait_for 60 found_desktop
desk=$DESKTOP
program Terminal
wait_window Terminal
t=$WINDOW
focus_until "$t" windowMenus 30
wait_for 15 in_menu Terminal Quit
record terminal
where=$(xdotool getmouselocation --shell 2> /dev/null)
xdotool mousemove 1700 900 click 1
wait_for 15 bar_window_is "$desk"
xdotool mousemove "$(echo "$where" | sed -n 's/^X=//p')" "$(echo "$where" | sed -n 's/^Y=//p')"
record desktop
expect "the desktop is up" test -n "$desk"
expect "the bar is for the desktop" bar_window_is "$desk"
expect "Terminal's menus are gone" not_terminal

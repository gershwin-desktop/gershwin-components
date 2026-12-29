#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A program's key equivalents with the bar closed: gs-client without a
# window (no window of its has the keyboard, so Menu takes all its keys),
# Alt-N chooses New and Super-O Open..., Command as either key; the
# program gets the action (gs-client prints "chosen TITLE").
# QUIRKS: Q223, Q224 (windowless programs), Q243 (Command as Alt and
# Super), Q226 (activation).
. "$(dirname "$0")/../lib.sh"
record start
client gs-client -windowless YES
no_window_left() {
  [ -z "$(xdotool search --onlyvisible --pid "$CLIENT_PID" 2> /dev/null)" ]
}
wait_for 15 no_window_left
wait_shows applicationMenus 20
wait_title File
record shown
chosen() {
  grep -q "^chosen $1\$" "$CLIENT_LOG"
}
before=$(menu_windows)
xdotool key alt+n
wait_for 5 chosen New
xdotool key super+o
wait_for 5 chosen "Open..."
# The title blinks for 0.15 s; the tree is read after it.
sleep 0.5
record_tree keys
expect "Alt-N chose New" chosen New
expect "Super-O chose Open..." chosen "Open..."
expect "no menu opened" menu_windows_are "$before"
expect "the bar still shows the application menus" is_shows applicationMenus

#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A program's action chosen in the Command-Space search: gs-client in
# front, Command-Space opens the box, "Open" is typed, Return chooses the
# first result (File > Open...), the program gets the action (gs-client
# prints "chosen TITLE") and its window has the keyboard again.
# QUIRKS: Q252 (Command-Space), Q309 (no first letters lost), Q314
# (Return chooses the highlighted result), Q324 (ranking), Q305 (the
# keyboard goes back to the program).
# Return comes right after the last key, as a quick typist presses it: the
# old Menu then shows the box again a moment after choosing (its search of
# the last key runs after the box closed) and leaves it up (S25, a QUIRKS
# row for the lead to add).
. "$(dirname "$0")/../lib.sh"
bug S25
record start
client gs-client
activate_until "$CLIENT_PID" windowMenus
wait_title Edit
record shown
chosen() {
  grep -q "^chosen $1\$" "$CLIENT_LOG"
}
before=$(menu_windows)
xdotool key alt+space
if wait_for 5 more_menu_windows "$before"; then
  echo opened > "$AB_RESULT/box.opened"
fi
xdotool type --delay 60 Open
# The results list opens as one more window of Menu.
wait_for 5 more_menu_windows "$((before + 1))"
xdotool key Return
wait_for 5 chosen "Open..."
wait_for 5 menu_windows_are "$before"
record_tree chosen
expect "Command-Space opened the box" menu_opened box
expect "Return chose Open..." chosen "Open..."
expect "the box and its results closed" menu_windows_are "$before"
expect "the program's window has the keyboard again" active_window_is "$CLIENT_WIN"
expect "the bar still shows the window's menus" is_shows windowMenus

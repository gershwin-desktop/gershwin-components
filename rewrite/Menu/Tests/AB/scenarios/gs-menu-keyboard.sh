#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A menu opened with the mouse and driven by the keyboard: a click on File,
# Down, Down and Return choose Open..., the menu closes and the program
# gets the action (gs-client prints "chosen TITLE").
# QUIRKS: Q240, Q241 (the keyboard of an open menu), Q226 (activation).
. "$(dirname "$0")/../lib.sh"
record start
client gs-client
activate_until "$CLIENT_PID" windowMenus
wait_title Edit
record shown

# file_index: the place of File among the bar's titles (0 is the system
# menu, the outline lists the others).
file_index() {
  "$inspect" outline 2> /dev/null | grep '^[^ ]' | grep -n '^File$' | cut -d: -f1
}
chosen() {
  grep -q "^chosen $1\$" "$CLIENT_LOG"
}
index=$(file_index)
pos=$("$inspect" titles 2> /dev/null | sed -n "$((${index:-0} + 1))p")
where=$(xdotool getmouselocation --shell 2> /dev/null)
px=$(echo "$where" | sed -n 's/^X=//p')
py=$(echo "$where" | sed -n 's/^Y=//p')
before=$(menu_windows)
if [ -n "$index" ] && [ -n "$pos" ]; then
  # shellcheck disable=SC2086
  xdotool mousemove ${pos% *} ${pos#* } click 1
  if wait_for 5 more_menu_windows "$before"; then
    echo opened > "$AB_RESULT/menu.opened"
  fi
  xdotool key Down
  sleep 0.3
  xdotool key Down
  sleep 0.3
  xdotool key Return
  wait_for 5 chosen "Open..."
  wait_for 3 menu_windows_are "$before"
else
  note "no File title on the bar"
fi
xdotool mousemove "$px" "$py"
record_tree chosen
expect "the click opened File" menu_opened menu
expect "Return chose Open..." chosen "Open..."
expect "the menu closed" menu_windows_are "$before"
expect "the bar still shows the window's menus" is_shows windowMenus

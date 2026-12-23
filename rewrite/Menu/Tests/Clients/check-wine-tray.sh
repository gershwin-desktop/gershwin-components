#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The X system tray (XEmbed) in MenuNext with a real Wine program: Wine
# offers its notification area icons only that way.  wine-tray.c, built
# here with winegcc, docks its icon at the left end of the status items; a
# left click reaches the program, a right click opens Wine's own menu and
# the item chosen reaches it, and Quit takes the icon off the bar.  Menu
# runs with the icon as the only status item shown, so it is the
# rightmost.  Skips (exit 0) without wine and winegcc.  MENU_BINARY
# (default the installed MenuNext), CHECK_DISPLAY.

MENU_BINARY=${MENU_BINARY:-/System/Library/CoreServices/Applications/MenuNext.app/MenuNext}
export MENU_BINARY
for tool in wine winegcc; do
  if ! command -v "$tool" > /dev/null 2>&1; then
    echo "SKIP: check-wine-tray.sh needs $tool"
    exit 0
  fi
done
. "$(dirname "$0")/check-common.sh"

if ! winegcc -mwindows -o "$work/wine-tray" "$here/wine-tray.c" -lshell32 -luser32 \
    > "$work/winegcc.log" 2>&1; then
  cat "$work/winegcc.log"
  echo "check: wine-tray.c does not build" >&2
  exit 2
fi

start_session
root=$abroot/$N
kill "$(cat "$root/menu.pid")" 2> /dev/null
sleep 1
"$MENU_BINARY" -MenuInspectorEnabled YES \
  -GSMenuExtraEnabled '("Tray explorer.exe")' > "$root/menu.log" 2>&1 &
echo $! > "$root/menu.pid"
wait_for 10 snap

shows_tray() {
  snap && awk -v name="$1" '
    /"extras"/ { inside = 1; next }
    inside && /"hidden"/ { hidden = ($0 ~ /: *1/) }
    inside && /"identifier"/ { id = $0; sub(/^[^:]*: *"/, "", id); sub(/".*/, "", id) }
    inside && /"width"/ { width = $0; gsub(/[^0-9.]/, "", width) }
    inside && /^    }/ { if (id == name && !hidden) { print width; found = 1 } hidden = 0; id = "" }
    END { exit !found }' "$work/snap.json" > "$work/width"
}
gone_tray() {
  ! shows_tray "$1"
}
said() {
  grep -q "^$1" "$work/wine.out"
}
# click_tray BUTTON: on the rightmost item, 8 pixels in from the bar's
# end (MBStatusItemsEdgeMargin).
click_tray() {
  screen=$(xdotool getdisplaygeometry | cut -d' ' -f1)
  width=$(cut -d. -f1 "$work/width")
  xdotool mousemove $((screen - 8 - ${width:-20} / 2)) 10 click "$1"
}

export WINEPREFIX="$work/prefix" WINEDEBUG=-all
wine "$work/wine-tray.exe.so" > "$work/wine.out" 2> "$work/wine.err" &
pids="$pids $!"
# The first run makes the Wine prefix, which takes a while.
expect "the program puts its icon in the tray" wait_for 120 said added
expect "it shows as a status item" wait_for 30 shows_tray "Tray explorer.exe"
sleep 2
click_tray 1
expect "a left click reaches the program" wait_for 10 said "left click"
# choose ROW (1 or 2): the row of the program's open menu, a window of
# its own whose two rows share its height (Wine moves it left at the
# screen's edge, so it is found rather than assumed at the pointer).
menu_window() {
  xdotool search --onlyvisible --class 'wine-tray' 2> /dev/null | while read -r w; do
    eval "$(xdotool getwindowgeometry --shell "$w")"
    [ "${HEIGHT:-0}" -gt 20 ] && echo "$w"
  done | tail -n 1
}
has_menu() {
  [ -n "$(menu_window)" ]
}
choose() {
  w=$(menu_window)
  [ -n "$w" ] || return 1
  eval "$(xdotool getwindowgeometry --shell "$w")"
  xdotool mousemove $((X + WIDTH / 2)) $((Y + HEIGHT * (2 * $1 - 1) / 4)) click 1
}
click_tray 3
expect "a right click opens its menu" wait_for 10 has_menu
choose 1
expect "the item chosen reaches the program" wait_for 10 said "menu 1"
click_tray 3
wait_for 10 has_menu
choose 2
expect "Quit ends the program" wait_for 10 said "menu 2"
expect "and its icon leaves the bar" wait_for 15 gone_tray "Tray explorer.exe"
wineserver -k > /dev/null 2>&1
finish

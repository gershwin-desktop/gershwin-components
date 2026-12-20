#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The freedesktop tray in MenuNext (PLAN "Status items" part 5), end to
# end: tray-client's item shows at the bar's right end, a left click opens
# its menu (DBusMenu) and a chosen item reaches the program, a right click
# opens it too and the middle button activates the item secondarily; an
# item without a menu is activated by the left button, asked for its
# context menu by the right and scrolled by the wheel; each item leaves
# the bar when its program ends.  Menu runs with the
# stand-in's items as the only status items shown, so the item is the
# rightmost.  MENU_BINARY (default the installed MenuNext), CHECK_DISPLAY.

MENU_BINARY=${MENU_BINARY:-/System/Library/CoreServices/Applications/MenuNext.app/MenuNext}
export MENU_BINARY
. "$(dirname "$0")/check-common.sh"
client=$here/obj/tray-client
if [ ! -x "$client" ]; then
  echo "check: build $here first (gmake there): $client is missing" >&2
  exit 2
fi

start_session
root=$abroot/$N
# Menu again, with only the stand-in's items among the status items.
kill "$(cat "$root/menu.pid")" 2> /dev/null
sleep 1
"$MENU_BINARY" -MenuInspectorEnabled YES \
  -GSMenuExtraEnabled '("Tray tray-client", "Tray plain")' > "$root/menu.log" 2>&1 &
echo $! > "$root/menu.pid"
wait_for 10 snap

# shows_tray NAME: the inspector lists the item, not hidden.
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
  grep -q "^$2" "$work/$1.out"
}
menu_windows() {
  xdotool search --onlyvisible --class '^Menu' 2> /dev/null | wc -l
}
more_menu_windows() {
  [ "$(menu_windows)" -gt "$1" ]
}
menu_windows_are() {
  [ "$(menu_windows)" -le "$1" ]
}
# click_tray BUTTON: on the rightmost item, 8 pixels in from the bar's
# end (MBStatusItemsEdgeMargin).
click_tray() {
  screen=$(xdotool getdisplaygeometry | cut -d' ' -f1)
  width=$(cut -d. -f1 "$work/width")
  xdotool mousemove $((screen - 8 - ${width:-20} / 2)) 10 click "$1"
}

"$client" > "$work/menu.out" 2>&1 &
pid=$!
pids="$pids $pid"
expect "the item registers with Menu's watcher" wait_for 5 said menu registered
expect "it shows at the bar's right end" wait_for 10 shows_tray "Tray tray-client"
before=$(menu_windows)
xdotool search --onlyvisible --class '^Menu' 2> /dev/null | sort > "$work/before"
click_tray 1
expect "a left click opens its menu" wait_for 5 more_menu_windows "$before"
expect "the program is told it opens" wait_for 5 said menu "about-to-show 0"
# The menu's first item, 10 pixels into the window that came.
xdotool search --onlyvisible --class '^Menu' 2> /dev/null | sort > "$work/after"
opened=$(comm -13 "$work/before" "$work/after" | tail -n 1)
eval "$(xdotool getwindowgeometry --shell "${opened:-0}" 2> /dev/null)"
xdotool mousemove $((${X:-0} + 20)) $((${Y:-0} + 10)) click 1
expect "a chosen item reaches the program" wait_for 5 said menu "clicked 1"
wait_for 3 menu_windows_are "$before"
click_tray 3
expect "a right click opens the menu too" wait_for 5 more_menu_windows "$before"
xdotool key Escape
wait_for 3 menu_windows_are "$before" || click_tray 1
wait_for 3 menu_windows_are "$before"
click_tray 2
expect "the middle button is the secondary activation" wait_for 5 said menu "secondary-activate "
kill "$pid"
expect "the item leaves the bar when its program ends" wait_for 10 gone_tray "Tray tray-client"

"$client" --no-menu --id plain > "$work/plain.out" 2>&1 &
pid=$!
pids="$pids $pid"
expect "an item without a menu shows" wait_for 10 shows_tray "Tray plain"
click_tray 1
expect "a left click activates it" wait_for 5 said plain "activate "
click_tray 3
expect "a right click asks for its context menu" wait_for 5 said plain "context-menu "
click_tray 2
expect "the middle button too" wait_for 5 said plain "secondary-activate "
click_tray 5
expect "the wheel scrolls it" wait_for 5 said plain "scroll "
kill "$pid"
expect "it leaves the bar too" wait_for 10 gone_tray "Tray plain"
finish

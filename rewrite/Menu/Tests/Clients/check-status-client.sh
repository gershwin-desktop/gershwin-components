#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The status items of other programs in MenuNext (PLAN "Status items"
# part 4), end to end: status-client loads StatusItems.bundle (given as
# the GSAppKitUserBundles default on its command line only, never saved),
# its items show at the bar's right end, a click reaches its action, a
# left click on the item with a menu opens it and a chosen entry (also of
# a submenu) runs in the program, the item leaves the bar when the program
# is killed, and a program that outlives Menu shows its item again when
# Menu is back.  Menu runs with only the stand-in's items among the status
# items, so the item is the rightmost.  MENU_BINARY (default the installed
# MenuNext), STATUS_BUNDLE (default the installed bundle), CHECK_DISPLAY.

MENU_BINARY=${MENU_BINARY:-/System/Library/CoreServices/Applications/MenuNext.app/MenuNext}
export MENU_BINARY
. "$(dirname "$0")/check-common.sh"
client=$here/obj/status-client
bundle=${STATUS_BUNDLE:-/System/Library/Bundles/StatusItems.bundle}
if [ ! -x "$client" ] || [ ! -d "$bundle" ]; then
  echo "check: build $here first (gmake there) and install the bundle: $client, $bundle" >&2
  exit 2
fi

start_session
root=$abroot/$N

# start_menu: Menu again, with only the stand-in's items among the
# status items.
start_menu() {
  "$MENU_BINARY" -MenuInspectorEnabled YES \
    -GSMenuExtraEnabled '("status-client stand", "status-client plain")' > "$root/menu.log" 2>&1 &
  echo $! > "$root/menu.pid"
  wait_for 10 snap
}
kill "$(cat "$root/menu.pid")" 2> /dev/null
sleep 1
start_menu

# shows_item NAME: the inspector lists the item, not hidden; its width is
# left in $work/width.
shows_item() {
  snap && awk -v name="$1" '
    /"extras"/ { inside = 1; next }
    inside && /"hidden"/ { hidden = ($0 ~ /: *1/) }
    inside && /"identifier"/ { id = $0; sub(/^[^:]*: *"/, "", id); sub(/".*/, "", id) }
    inside && /"width"/ { width = $0; gsub(/[^0-9.]/, "", width) }
    inside && /^    }/ { if (id == name && !hidden) { print width; found = 1 } hidden = 0; id = "" }
    END { exit !found }' "$work/snap.json" > "$work/width"
}
gone_item() {
  ! shows_item "$1"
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
# click_item BUTTON: on the rightmost item, 8 pixels in from the bar's end
# (MBStatusItemsEdgeMargin).
click_item() {
  screen=$(xdotool getdisplaygeometry | cut -d' ' -f1)
  width=$(cut -d. -f1 "$work/width")
  xdotool mousemove $((screen - 8 - ${width:-20} / 2)) 10 click "$1"
}
# run_client NAME: starts the stand-in with the bundle, in the session.
run_client() {
  "$client" "$1" -GSAppKitUserBundles "(\"$bundle\")" > "$work/$1.out" 2>&1 &
  PID=$!
  pids="$pids $PID"
}

run_client stand
expect "the program starts and makes its item" wait_for 10 said stand ready
expect "its item shows at the bar's right end" wait_for 10 shows_item "status-client stand"
before=$(menu_windows)
xdotool search --onlyvisible --class '^Menu' 2> /dev/null | sort > "$work/before"
click_item 1
expect "a click opens its menu" wait_for 5 more_menu_windows "$before"
expect "the program is told it opens" wait_for 5 said stand menu-opened
xdotool search --onlyvisible --class '^Menu' 2> /dev/null | sort > "$work/after"
opened=$(comm -13 "$work/before" "$work/after" | tail -n 1)
eval "$(xdotool getwindowgeometry --shell "${opened:-0}" 2> /dev/null)"
xdotool mousemove $((${X:-0} + 20)) $((${Y:-0} + 10)) click 1
expect "a chosen entry runs in the program" wait_for 5 said stand "chosen First"
wait_for 3 menu_windows_are "$before"
# The submenu's entry: the third row (First, separator, More); hovering
# over More opens the submenu beside it, in a window of its own.
click_item 1
wait_for 5 more_menu_windows "$before"
xdotool search --onlyvisible --class '^Menu' 2> /dev/null | sort > "$work/after"
opened=$(comm -13 "$work/before" "$work/after" | tail -n 1)
eval "$(xdotool getwindowgeometry --shell "${opened:-0}" 2> /dev/null)"
xdotool mousemove $((${X:-0} + 20)) $((${Y:-0} + 40))
wait_for 5 more_menu_windows $((before + 1))
xdotool search --onlyvisible --class '^Menu' 2> /dev/null | sort > "$work/sub"
submenu=$(comm -13 "$work/after" "$work/sub" | tail -n 1)
eval "$(xdotool getwindowgeometry --shell "${submenu:-0}" 2> /dev/null)"
xdotool mousemove $((${X:-0} + 20)) $((${Y:-0} + 10)) click 1
expect "an entry of a submenu runs in the program" wait_for 5 said stand "chosen Deep"
xdotool key Escape
wait_for 3 menu_windows_are "$before"

# Menu restarts: the program's item comes back without the program doing
# anything.
kill "$(cat "$root/menu.pid")" 2> /dev/null
expect "the item leaves with Menu" wait_for 10 gone_item "status-client stand"
start_menu
expect "the program's item is back when Menu is" wait_for 15 shows_item "status-client stand"

kill "$PID"
expect "the item leaves the bar when its program ends" wait_for 10 gone_item "status-client stand"
kill -9 "$PID" 2> /dev/null

run_client plain
expect "a second program's item shows" wait_for 15 shows_item "status-client plain"
click_item 1
expect "a click reaches its action" wait_for 5 said plain clicked
kill -9 "$PID"
expect "an item leaves when its program is killed" wait_for 10 gone_item "status-client plain"
finish

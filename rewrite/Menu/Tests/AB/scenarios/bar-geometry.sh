#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The bar window itself: across the primary monitor at the top, a dock
# that reserves its strip, and the same after the screen size changes.
# Records no step (the menus of the two Menus differ until slice S2); the
# expects state the geometry both must have.
# QUIRKS: Q074, Q077, Q078, Q079, Q080, Q081, Q085, Q086, Q093, Q094.
. "$(dirname "$0")/../lib.sh"

# bar_frame FIELD: x, y, width or height of the inspector's bar frame.
bar_frame() {
  "$inspect" snapshot 2> /dev/null | tr -d ' \n' |
    sed -n 's/.*"barFrame":\[\([^]]*\)\].*/\1/p' |
    awk -F, -v f="$1" '{i = (f == "x") ? 1 : (f == "y") ? 2 : (f == "width") ? 3 : 4; printf "%d", $i}'
}

# bar_xid: the mapped window titled Menu of the bar's size.
bar_xid() {
  w=$(bar_frame width)
  h=$(bar_frame height)
  for id in $(xdotool search --name '^Menu$' 2> /dev/null); do
    if xwininfo -id "$id" 2> /dev/null | grep -q "Width: $w\$" &&
       xwininfo -id "$id" 2> /dev/null | grep -q "Height: $h\$"; then
      echo "$id"
      return 0
    fi
  done
  return 1
}

screen_width() {
  xdpyinfo | sed -n 's/^ *dimensions: *\([0-9]*\)x.*/\1/p'
}

# at_top_across: the bar spans the screen's width with its top at row 0.
at_top_across() {
  id=$(bar_xid) || return 1
  xwininfo -id "$id" | grep -q "Absolute upper-left Y: *0\$" &&
    [ "$(bar_frame width)" = "$(screen_width)" ]
}

# strut_is: _NET_WM_STRUT_PARTIAL reserves the bar's height over its width.
strut_is() {
  id=$(bar_xid) || return 1
  h=$(bar_frame height)
  last=$(($(bar_frame width) - 1))
  xprop -id "$id" _NET_WM_STRUT_PARTIAL |
    grep -q "= 0, 0, $h, 0, 0, 0, 0, 0, 0, $last, 0, 0\$"
}

is_dock() {
  id=$(bar_xid) || return 1
  xprop -id "$id" _NET_WM_WINDOW_TYPE | grep -q "_NET_WM_WINDOW_TYPE_DOCK\$" &&
    xprop -id "$id" _NET_WM_STATE | grep -q "STICKY.*SKIP_TASKBAR.*SKIP_PAGER"
}

# workarea_below_bar: the window manager's work area starts under the bar.
workarea_below_bar() {
  xprop -root _NET_WORKAREA | grep -q "= 0, $(bar_frame height), $(screen_width),"
}

wait_for 10 at_top_across
wait_for 10 workarea_below_bar
expect "the bar spans the top of the screen" at_top_across
expect "the bar is a sticky dock" is_dock
expect "the strut reserves the bar's strip" strut_is
expect "the work area starts under the bar" workarea_below_bar

output=$(xrandr | awk '/ connected/ {print $1; exit}')
if xrandr | grep -q '^ *1280x1024 '; then
  xrandr --output "$output" --mode 1280x1024
  wait_for 10 at_top_across
  wait_for 10 workarea_below_bar
  expect "after a smaller screen: the bar spans it" at_top_across
  expect "after a smaller screen: the strut follows" strut_is
  expect "after a smaller screen: the work area follows" workarea_below_bar
  xrandr --output "$output" --mode 1920x1080
  wait_for 10 at_top_across
  wait_for 10 workarea_below_bar
  expect "back to the larger screen: the bar spans it" at_top_across
  expect "back to the larger screen: the work area follows" workarea_below_bar
else
  note "the display offers no 1280x1024 mode; screen change not tried"
fi

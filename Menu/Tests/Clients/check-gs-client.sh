#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Runs every switch of gs-client against the Menu of a private session and
# checks what the inspector reports.  Build first (gmake here, and in
# ../AB).  Exit 0 when every check holds.
#
#   sh check-gs-client.sh        (CHECK_DISPLAY=241, MENU_BINARY=...)

. "$(dirname "$0")/check-common.sh"
client=$here/gs-client.app/gs-client
[ -x "$client" ] || { echo "check: build gs-client first" >&2; exit 2; }

start_session
settle || bad "start: system menu alone" "$(top shows)"

# run_client NAME ARGS...: starts it, sets PID and WIN, waits for its window.
run_client() {
  "$client" "$@" > "$work/client.log" 2>&1 &
  PID=$!
  pids="$pids $PID"
  WIN=
  wait_for 15 find_window
}
find_window() {
  WIN=$(window_of "$PID" gs-client)
  [ -n "$WIN" ]
}
# stop_client NAME: SIGTERM, then SIGKILL after 5 s.  The toolkit's
# SIGTERM handler calls -terminate: from the signal handler and now and
# then returns without quitting (QUIRKS S08); a program left running
# would show its menus in the next case.  Its log is kept then.
stop_client() {
  kill "$PID" 2> /dev/null
  n=0
  while kill -0 "$PID" 2> /dev/null && [ "$n" -lt 50 ]; do
    sleep 0.1
    n=$((n + 1))
  done
  if kill -0 "$PID" 2> /dev/null; then
    keep=${TMPDIR:-/tmp}/gs-client-ignored-term.$$.$1.log
    cp "$work/client.log" "$keep" 2> /dev/null
    echo "note  $1: gs-client ignored SIGTERM, killed (log in $keep)"
    kill -KILL "$PID" 2> /dev/null
  fi
  wait "$PID" 2> /dev/null
  settle || bad "after $1: back to the system menu" "$(top shows)"
}
# in_state STATE: the bar is in that state for this program.
in_state() {
  snap && [ "$(top shows)" = "$1" ] && [ "$(top applicationName)" = gs-client ]
}
focused() {
  activate "$WIN"
  in_state windowMenus
}

# 1. No switch: the program's menus, About and Quit gathered in a menu
#    named after the program.
run_client
expect "default: window appears" test -n "$WIN"
wait_for 10 focused
expect "default: bar shows the window's menus" in_state windowMenus
expect "default: bar is for the window" test "$(top window)" = "$(printf '%d' "$WIN")"
expect "default: File menu" has_title File
expect "default: Edit menu" has_title Edit
expect "default: Save enabled" enabled_title Save
expect "default: Revert enabled" enabled_title Revert
expect "default: About" has_title About
expect "default: Quit item" has_title "Quit gs-client"
stop_client default

# 2. -infoSubmenu: the Info submenu is flattened, About gets the name.
run_client -infoSubmenu YES
wait_for 10 focused
expect "infoSubmenu: bar shows the window's menus" in_state windowMenus
expect "infoSubmenu: About <Name>" has_title "About gs-client"
expect "infoSubmenu: Preferences kept" has_title "Preferences..."
expect "infoSubmenu: no Info submenu left" sh -c "! grep -q '\"title\": \"Info\"' $work/snap.json"
expect "infoSubmenu: Quit item" has_title "Quit gs-client"
stop_client infoSubmenu

# 3. -noQuit: Menu adds no Quit to a GNUstep program on purpose (the
#    Workspace has none and must keep it so; MenuQuitPolicy.h).
run_client -noQuit YES
wait_for 10 focused
expect "noQuit: bar shows the window's menus" in_state windowMenus
expect "noQuit: no Quit item" sh -c "! grep -q '\"title\": \"Quit' $work/snap.json"
stop_client noQuit

# 4. -fileFirst: Quit moves from File into the application menu named after
#    the program, as for other programs (QUIRKS S05; before, Quit stayed in
#    File behind an empty, disabled application menu).
run_client -fileFirst YES
wait_for 10 focused
expect "fileFirst: bar shows the window's menus" in_state windowMenus
# The part of the snapshot from one menu's items to the next menu's title.
menu_part() {
  tr -d ' \n' < "$work/snap.json" | sed -n "s/.*\"title\":\"$1\",\"items\":\(.*\)\"title\":\"$2\".*/\1/p"
}
quit_in_app_menu() {
  menu_part gs-client File | grep -q '"title":"Quitgs-client"'
}
expect "fileFirst: Quit in the application menu" quit_in_app_menu
no_quit_in_file() {
  ! menu_part File Edit | grep -q '"title":"Quitgs-client"'
}
expect "fileFirst: no Quit left in File" no_quit_in_file
stop_client fileFirst

# 5. -windowless: no window left, the application menus show.
run_client -windowless YES
wait_for 20 in_state applicationMenus
expect "windowless: bar shows the application menus" in_state applicationMenus
expect "windowless: no window" test "$(top window)" = 0
expect "windowless: Quit item" has_title "Quit gs-client"
expect "windowless: File menu" has_title File
stop_client windowless

# 6. -changeMenuAfter: the rename and the disabled item arrive.
run_client -changeMenuAfter 5
wait_for 10 focused
expect "changeMenuAfter: before, Save is there" enabled_title Save
expect "changeMenuAfter: before, Revert enabled" enabled_title Revert
changed() {
  snap && has_title "Save As Changed"
}
wait_for 15 changed
expect "changeMenuAfter: renamed item shows" has_title "Save As Changed"
expect "changeMenuAfter: disabled item shows" disabled_title Revert
stop_client changeMenuAfter

# 7. -twoWindows: two windows, one menu, the bar follows the focus.
run_client -twoWindows YES
first=$WIN
second=$(xdotool search --pid "$PID" --name "Stand-in two" 2> /dev/null | while read w; do
  if xprop -id "$w" WM_CLASS 2> /dev/null | grep -q '"gs-client", "gs-client"'; then
    echo "$w"
  fi
done | sed -n 1p)
expect "twoWindows: second window appears" test -n "$second"
bar_window_is() {
  snap && [ "$(top window)" = "$(printf '%d' "$1")" ]
}
activate "$first"
wait_for 10 bar_window_is "$first"
expect "twoWindows: bar for the first window" bar_window_is "$first"
expect "twoWindows: first window has the menus" has_title File
activate "$second"
wait_for 10 bar_window_is "$second"
expect "twoWindows: bar for the second window" bar_window_is "$second"
expect "twoWindows: second window has the menus" has_title File
stop_client twoWindows

# 8. -slowMenuMs: the menu arrives about that much later, and the bar
#    keeps answering meanwhile.
mark=$("$inspect" now)
run_client
wait_for 10 focused
base=$(menu_delay_ms "$mark")
stop_client slowBaseline
mark=$("$inspect" now)
run_client -slowMenuMs 2500
sleep 1
expect "slowMenuMs: the bar answers while the program stalls" snap
wait_for 15 focused
slow=$(menu_delay_ms "$mark")
expect "slowMenuMs: menu arrives late ($slow ms, without $base ms)" \
  test "${slow:-0}" -ge $((${base:-0} + 1800))
expect "slowMenuMs: menu shows in the end" in_state windowMenus
stop_client slowMenuMs

# 9. -crashAfterMs: the program ends abruptly; the bar goes back to the
#    system menu within 3 s and never shows the dead program's menus
#    (QUIRKS S04: they stayed until a sweep, about 13 s).
run_client -crashAfterMs 3000
wait_for 10 focused
expect "crashAfterMs: menus show before the crash" in_state windowMenus
gone() {
  ! kill -0 "$PID" 2> /dev/null
}
wait_for 10 gone
expect "crashAfterMs: the program ended" gone
t0=$("$inspect" now)
if wait_for 3 shows_is systemMenuOnly; then
  t1=$("$inspect" now)
  ok "crashAfterMs: bar back to the system menu after $(awk "BEGIN { printf \"%d\", $t1 - $t0 }") ms"
else
  menu_pid=$(cat "$abroot/$N/menu.pid" 2> /dev/null)
  if kill -0 "${menu_pid:-0}" 2> /dev/null; then
    bad "crashAfterMs: bar back to the system menu within 3 s" "shows $(top shows)"
  else
    bad "crashAfterMs: bar back to the system menu within 3 s" \
      "Menu itself is gone; last lines of its log: $(tail -3 "$abroot/$N/menu.log" | tr '\n' ' ')"
  fi
fi
wait "$PID" 2> /dev/null

finish

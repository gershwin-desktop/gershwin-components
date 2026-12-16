#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Runs every switch of dbusmenu-client against the installed Menu (or the
# one in MENU_BINARY) in a private session and checks what the inspector
# reports.  One line per check:
#
#   ok    NAME             the check holds
#   FAIL  NAME: detail     the check does not hold (exit status 1)
#   XFAIL NAME: detail     a known problem of the Menu: the behavior a user
#                          needs does not happen (the rewrite must pass it)
#   XPASS NAME             a known problem that no longer shows
#
#   sh check-dbusmenu-client.sh [N]      N = display number (or CHECK_DISPLAY), default 242
#
# Build first: gmake in this directory and in ../AB.  Needs a display
# number nobody uses; the session is stopped at the end.  Each case starts
# a fresh Menu: X reuses window ids, and Menu remembers per window id that
# a program had no menu.

here=$(cd "$(dirname "$0")" && pwd)
ab=$here/../AB
n=${1:-${CHECK_DISPLAY:-242}}
client=$here/obj/dbusmenu-client
inspect=$ab/obj/menu-inspect
root=${AB_ROOT:-/tmp/ab-session}/$n
work=$root/check
failures=0
client_pid=
session_started=0

for f in "$client" "$inspect"; do
  if [ ! -x "$f" ]; then
    echo "check-dbusmenu-client: $f is not built (gmake there)" >&2
    exit 2
  fi
done
if [ -e "/tmp/.X11-unix/X$n" ]; then
  echo "check-dbusmenu-client: display :$n is in use" >&2
  exit 2
fi

cleanup() {
  stop_client
  if [ "$session_started" = 1 ]; then
    sh "$ab/session.sh" stop "$n" > /dev/null 2>&1
  fi
}
trap cleanup EXIT INT TERM

sh "$ab/session.sh" start "$n" || exit 2
session_started=1
mkdir -p "$work"
. "$root/env.sh"

# ---- reporting --------------------------------------------------------

ok()    { echo "ok    $1"; }
fail()  { echo "FAIL  $1: $2"; failures=$((failures + 1)); }
xfail() { echo "XFAIL $1: $2"; }
xpass() { echo "XPASS $1"; }

# ---- the client -------------------------------------------------------

stop_client() {
  if [ -n "$client_pid" ]; then
    kill "$client_pid" 2> /dev/null
    wait "$client_pid" 2> /dev/null
    client_pid=
  fi
}

# start_client ARGS...: a fresh Menu, the client, its window activated.
start_client() {
  stop_client
  sh "$ab/session.sh" menu "$n" > /dev/null 2>&1
  : > "$work/out"
  "$client" "$@" > "$work/out" 2>&1 &
  client_pid=$!
  i=0
  while ! grep -q '^ready' "$work/out" && [ $i -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  win=$(sed -n 's/^window //p' "$work/out")
  # Let the window manager finish mapping before activating, as a user
  # would see the window first.
  sleep 1.2
  xdotool windowactivate "$win" 2> /dev/null
}

client_said() {
  grep -q "$1" "$work/out"
}

# ---- the inspector ----------------------------------------------------

snapshot() {
  "$inspect" snapshot > "$work/snap.json" 2> /dev/null
}

shows() {
  snapshot
  sed -n 's/^  "shows" *: *"\(.*\)",*$/\1/p' "$work/snap.json"
}

# The application menu as one line: titles in order, a submenu's items
# indented by two spaces, joined with "|".  The system menu (the first
# item) is left out.  The inspector prints one key per line and indents
# each level of items by six spaces, items starting at eight.
tree() {
  snapshot
  sed -n '/^  "menu"/,$p' "$work/snap.json" | awk '
    /^ *"title"/ {
      n = match($0, /[^ ]/) - 1
      if (n < 8 || (n - 8) % 6 != 0) next
      l = (n - 8) / 6
      t = $0
      sub(/^ *"title" *: *"/, "", t)
      sub(/",?$/, "", t)
      if (l == 0) skip = (t == "\\u2318")
      if (!skip) printf "%*s%s|", l * 2, "", t
    }'
}

# wait_tree EXPECTED [SECONDS]: polls until the tree is EXPECTED.
wait_tree() {
  limit=$(( ${2:-10} * 5 ))
  i=0
  while [ $i -lt "$limit" ]; do
    last=$(tree)
    if [ "$last" = "$1" ]; then
      return 0
    fi
    sleep 0.2
    i=$((i + 1))
  done
  return 1
}

wait_client() {
  limit=$(( ${2:-5} * 10 ))
  i=0
  while [ $i -lt "$limit" ]; do
    if client_said "$1"; then
      return 0
    fi
    sleep 0.1
    i=$((i + 1))
  done
  return 1
}

# The bar items of the fonts of a Gershwin session: the application menu
# starts at x=140, File at 197, Edit at 243, each menu's first item at y=34.
click_bar() {
  xdotool mousemove "$1" 11
  sleep 0.3
  xdotool click 1
  sleep 0.8
  xdotool mousemove "$1" 34
  sleep 0.3
  xdotool click 1
  sleep 0.4
}

# click_until X PATTERN: click_bar, and again (twice at most) while the
# client has not said PATTERN.  A first click is sometimes lost while the
# bar is still settling after the menu appeared.
click_until() {
  for attempt in 1 2 3; do
    click_bar "$1"
    if wait_client "$2" 2; then
      return 0
    fi
  done
  return 1
}

# ---- the expected trees -----------------------------------------------

app_menu="Dbusmenu Client|  Quit Dbusmenu Client|"
file_menu="File|  New|  Open|"
edit_menu="Edit|  Cut|  Copy|  Paste|"
view_menu="View|  Zoom In|  Zoom Out|"
full="$app_menu$file_menu$edit_menu$view_menu"

# ---- the cases --------------------------------------------------------

# default: X properties and RegisterWindow, the interface at once
start_client
if wait_tree "$full"; then
  ok "default: menu tree"
else
  fail "default: menu tree" "got: $last"
fi
if [ "$(shows)" = "windowMenus" ]; then
  ok "default: state windowMenus"
else
  fail "default: state windowMenus" "got: $(shows)"
fi
snapshot
if grep -q "\"window\": $win," "$work/snap.json"; then
  ok "default: bar is for the client window $win"
else
  fail "default: bar is for the client window" "window $win not in snapshot"
fi
if click_until 197 "^activated 10"; then
  ok "default: clicking File > New sends Event for item 10"
else
  fail "default: clicking File > New sends Event" "client said: $(tr '\n' ' ' < "$work/out")"
fi
# Menu moves the program's Quit into the application menu; it must still
# reach the program as the program's own item.
start_client
wait_tree "$full" > /dev/null
if click_until 140 "^activated 13"; then
  ok "default: Quit in the application menu sends Event for item 13"
else
  fail "default: Quit in the application menu sends Event" "client said: $(tr '\n' ' ' < "$work/out")"
fi

# --no-quit: Menu adds a Quit of its own, and it ends the program
start_client --no-quit
if wait_tree "$full"; then
  ok "no-quit: Menu adds Quit to the application menu"
else
  fail "no-quit: Menu adds Quit to the application menu" "got: $last"
fi
# The click can land before the bar has laid out its titles; one more
# click after 3 s tells a slow bar from a Quit that does nothing.
click_bar 140
for attempt in 1 2; do
  i=0
  while kill -0 "$client_pid" 2> /dev/null && [ $i -lt 30 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  if kill -0 "$client_pid" 2> /dev/null && [ $attempt = 1 ]; then
    click_bar 140
  fi
done
if kill -0 "$client_pid" 2> /dev/null; then
  fail "no-quit: Quit added by Menu ends the program" "still running 6 s after the click"
else
  ok "no-quit: Quit added by Menu ends the program"
fi
if client_said "^activated"; then
  fail "no-quit: no Event for a Quit the program does not have" "$(grep '^activated' "$work/out")"
else
  ok "no-quit: no Event for a Quit the program does not have"
fi
client_pid=

# --props-only: only the X properties, no RegisterWindow
start_client --props-only
if wait_tree "$full"; then
  ok "props-only: menu found from the X properties"
else
  fail "props-only: menu found from the X properties" "got: $last"
fi

# --late-export: the interface comes later than the properties.  A new
# window is focused by the window manager when it appears, and Menu asks for
# its menu then (and 150 ms after RegisterWindow), before the program has
# exported.  Menu retries with growing delays, so the full menu should show
# once the program has exported.  It does not: the first failed load is
# cached as "no menu" for 30 s, which defeats the retries, and the bar shows
# only the Quit Menu adds.  With 600 ms the outcome depends on how busy Menu
# is (a race); with 3000 ms Menu always asks first.  These are XFAIL (the
# user needs the full menu) or XPASS (the race did not show); the hard check
# is that the bar stays usable.
late_export() {
  name=$1
  shift
  start_client "$@"
  wait_client "^exported" 6 > /dev/null
  # Required since Menu keeps the window while its retry is on the way
  # (QUIRKS S02).
  if wait_tree "$full" 6; then
    ok "$name: full menu once the program has exported"
  else
    fail "$name: full menu once the program has exported" "got: $last (shows $(shows))"
  fi
  state=$(shows)
  if [ "$state" = "addedMenu" ] || [ "$state" = "windowMenus" ]; then
    ok "$name: bar stays usable ($state)"
  else
    fail "$name: bar stays usable" "state $state"
  fi
}
late_export "late-export 600" --late-export 600
late_export "late-export 600 props-only" --props-only --late-export 600
late_export "late-export 3000" --late-export 3000

# --children-on-about-to-show: submenus empty until AboutToShow
start_client --children-on-about-to-show
if wait_tree "$full"; then
  ok "children-on-about-to-show: submenus filled"
else
  fail "children-on-about-to-show: submenus filled" "got: $last"
fi
if client_said "^about-to-show 1" && client_said "^about-to-show 2" \
   && client_said "^about-to-show 3"; then
  ok "children-on-about-to-show: AboutToShow sent for items 1, 2 and 3"
else
  fail "children-on-about-to-show: AboutToShow sent for items 1, 2 and 3" \
       "client said: $(tr '\n' ' ' < "$work/out")"
fi

# --layout-update-after 3: a label changes and an item is disabled, with
# LayoutUpdated; the bar must show both without a window switch
start_client --layout-update-after 3
wait_tree "$full" 5 > /dev/null
changed="$app_menu${file_menu%Open|}Open Changed|$edit_menu$view_menu"
if wait_tree "$changed" 8; then
  ok "layout-update-after: changed label shown"
else
  fail "layout-update-after: changed label shown" "got: $last"
fi
if grep -B1 '"title": "Copy"' "$work/snap.json" | grep -q '"enabled": 0'; then
  ok "layout-update-after: disabled item shown disabled"
else
  fail "layout-update-after: disabled item shown disabled" "Copy still enabled"
fi

# --focus-juggle: the active window passes to a helper window (another
# window of the program, without a menu) and back, 1.5 s after the
# activation, when the bar already shows the menu.  The final state must be
# the program's menu again.  Whether the bar flickers to another state in
# between is a known problem (it does, in about half of the runs: nothing,
# the system menu, the added menu, then the menu again).
start_client --focus-juggle --juggle-delay 1500
wait_tree "$full" 5 > /dev/null
wait_client "^juggle end" 6 > /dev/null
if client_said "^juggle begin" && client_said "^juggle end"; then
  ok "focus-juggle: client moved the focus away and back"
else
  fail "focus-juggle: client moved the focus away and back" "client said: $(tr '\n' ' ' < "$work/out")"
fi
if wait_tree "$full" 8 && [ "$(shows)" = "windowMenus" ]; then
  ok "focus-juggle: menu shown again after the juggling"
else
  fail "focus-juggle: menu shown again after the juggling" "got: $last (shows $(shows))"
fi
"$inspect" events > "$work/events.json" 2> /dev/null
# states after the first windowMenus: any other one is a flicker
flicker=$(sed -n 's/^ *"shows" *: *"\(.*\)",*$/\1/p' "$work/events.json" \
          | awk '/windowMenus/ { seen = 1; next } seen { print }' | tr '\n' ' ')
if [ -z "$flicker" ]; then
  xpass "focus-juggle: no state change while the focus is away"
else
  xfail "focus-juggle: no state change while the focus is away" "states after windowMenus: $flicker"
fi
# The same with the focus leaving 150 ms after the activation, while Menu
# is still loading the menu.
start_client --focus-juggle
wait_client "^juggle end" 6 > /dev/null
if wait_tree "$full" 8 && [ "$(shows)" = "windowMenus" ]; then
  ok "focus-juggle 150: menu shown after the juggling"
else
  fail "focus-juggle 150: menu shown after the juggling" "got: $last (shows $(shows))"
fi

echo "failures: $failures"
[ "$failures" -eq 0 ]

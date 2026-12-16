#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The helpers of the A/B scenarios (sourced by scenarios/NAME.sh after
# ab.sh has started the private session; see README.md).  ab.sh sets
# AB_N (the display number) and AB_RESULT (the scenario's result
# directory) in the environment.  Everything here talks to the display
# only through menu-inspect and xdotool.
#
# Clients are started with `client`, never by hand, so they are stopped
# when the scenario ends.  A step is recorded with `record`, a check of the
# correct behavior is written with `expect`.

ab_dir=$(cd "$(dirname "$0")/.." && pwd)
ab_clients=$ab_dir/../Clients
inspect=$ab_dir/obj/menu-inspect
: "${AB_ROOT:=/tmp/ab-session}"

if [ -z "${AB_N:-}" ] || [ -z "${AB_RESULT:-}" ]; then
  echo "lib.sh: AB_N and AB_RESULT are set by ab.sh; run scenarios through it" >&2
  exit 2
fi
. "$AB_ROOT/$AB_N/env.sh"

AB_PIDS=
AB_START=$("$inspect" now)
: > "$AB_RESULT/steps"
: > "$AB_RESULT/notes"
: > "$AB_RESULT/expects"

# terminate PID: TERM, then KILL after 5 s.  A GNUstep program now and then
# ignores TERM (its backend ends the program from the signal handler, QUIRKS
# S08), and a program left behind would hold the next scenario's state.
terminate() {
  kill "$1" 2> /dev/null
  t=0
  while alive "$1" && [ "$t" -lt 50 ]; do
    sleep 0.1
    t=$((t + 1))
  done
  if alive "$1"; then
    kill -9 "$1" 2> /dev/null
  fi
  wait "$1" 2> /dev/null
}

ab_cleanup() {
  for p in $AB_PIDS; do
    terminate "$p"
  done
}
trap 'ab_cleanup' EXIT
trap 'exit 130' INT TERM

# ms_since MARK: milliseconds from MARK (menu-inspect now) to now.
ms_since() {
  awk -v a="$1" -v b="$("$inspect" now)" 'BEGIN { printf "%d", b - a }'
}

# note TEXT: a line in the result.
note() {
  echo "$*" >> "$AB_RESULT/notes"
}

# bug ID: this scenario covers a known bug of the old Menu (a QUIRKS id such
# as S03).  An expect that fails here is XFAIL on the old Menu, FAIL on the
# new one.
bug() {
  echo "$1" > "$AB_RESULT/bug"
}

# expect NAME COMMAND...: a check of the behavior the user needs.  ab.sh
# turns the result into ok, FAIL, XFAIL or XPASS.
expect() {
  name=$1
  shift
  if "$@" > /dev/null 2>&1; then
    echo "pass $name" >> "$AB_RESULT/expects"
  else
    echo "fail $name" >> "$AB_RESULT/expects"
  fi
}

# wait_for SECONDS COMMAND...: polls every 0.2 s; returns 1 and writes a
# note on timeout, so the record that follows shows the state it got stuck in.
wait_for() {
  limit=$(($1 * 5))
  shift
  i=0
  while [ "$i" -lt "$limit" ]; do
    if "$@"; then
      return 0
    fi
    sleep 0.2
    i=$((i + 1))
  done
  note "timeout waiting for: $*"
  return 1
}

# shows_now: the state name the bar is in.
shows_now() {
  "$inspect" snapshot 2> /dev/null | sed -n 's/^  "shows" *: *"\(.*\)",*$/\1/p'
}

# is_shows STATE: the bar is in that state.
is_shows() {
  [ "$(shows_now)" = "$1" ]
}

# wait_shows STATE [SECONDS]: until the bar is in that state (default 15 s).
wait_shows() {
  wait_for "${2:-15}" is_shows "$1"
}

# has_title TITLE: an item or menu of that title is in the bar's menus
# (the system menu excluded).
has_title() {
  "$inspect" outline 2> /dev/null | sed 's/^ *//; s/ (disabled)$//' | grep -qxF "$1"
}

# wait_title TITLE [SECONDS]
wait_title() {
  wait_for "${2:-15}" has_title "$1"
}

# in_menu MENU ITEM: a top-level menu MENU has a direct item ITEM.
in_menu() {
  "$inspect" outline 2> /dev/null | awk -v menu="$1" -v item="$2" '
    /^[^ ]/ { top = $0; sub(/ \(disabled\)$/, "", top); next }
    /^  [^ ]/ { t = $0; sub(/^  /, "", t); sub(/ \(disabled\)$/, "", t)
                if (top == menu && t == item) { found = 1 } }
    END { exit found ? 0 : 1 }'
}

# is_disabled TITLE: the item is shown and disabled.
is_disabled() {
  "$inspect" outline 2> /dev/null | sed 's/^ *//' | grep -qxF "$1 (disabled)"
}

# client NAME ARGS...: starts a stand-in of Tests/Clients (gs-client,
# nomenu-client or dbusmenu-client) and waits for its window.  Sets
# CLIENT_PID and CLIENT_WIN (the window, as xdotool takes it) and keeps the
# program's output in client-N.log of the result directory.
client() {
  name=$1
  shift
  case "$name" in
    gs-client) bin=$ab_clients/gs-client.app/gs-client ;;
    nomenu-client|dbusmenu-client) bin=$ab_clients/obj/$name ;;
    *) echo "lib.sh: no stand-in named $name" >&2; return 2 ;;
  esac
  if [ ! -x "$bin" ]; then
    echo "lib.sh: build $name first (gmake in $ab_clients)" >&2
    return 2
  fi
  # The log is named before the program starts: its pid is known only after.
  AB_CLIENT_COUNT=$((${AB_CLIENT_COUNT:-0} + 1))
  CLIENT_LOG=$AB_RESULT/client-$AB_CLIENT_COUNT.log
  "$bin" "$@" > "$CLIENT_LOG" 2>&1 &
  CLIENT_PID=$!
  AB_PIDS="$AB_PIDS $CLIENT_PID"
  CLIENT_WIN=
  wait_for 15 client_window_found "$name"
  # The window manager maps and focuses it; the scenario takes it from here.
  return 0
}

client_window_found() {
  case "$1" in
    gs-client) CLIENT_WIN=$(window_of "$CLIENT_PID" gs-client) ;;
    nomenu-client)
      grep -q '^ready' "$CLIENT_LOG" && CLIENT_WIN=0x$(sed -n 's/^window //p' "$CLIENT_LOG") ;;
    dbusmenu-client)
      grep -q '^ready' "$CLIENT_LOG" && CLIENT_WIN=$(sed -n 's/^window //p' "$CLIENT_LOG") ;;
  esac
  [ -n "$CLIENT_WIN" ] && [ "$CLIENT_WIN" != 0x ]
  rc=$?
  if [ "$rc" -eq 0 ]; then
    eval "AB_WIN_$CLIENT_PID=\$CLIENT_WIN"
  fi
  return $rc
}

# window_of PID CLASS: the program's own X window (the one naming the class),
# not the icon or the frame the window manager adds.
window_of() {
  for w in $(xdotool search --pid "$1" 2> /dev/null); do
    if xprop -id "$w" WM_CLASS 2> /dev/null | grep -q "\"$2\", \"$2\""; then
      echo "$w"
      return 0
    fi
  done
  return 1
}

# client_line KEY: the value of the first line "KEY VALUE" the last started
# client printed (nomenu-client: dialog, helper; dbusmenu-client: window).
client_line() {
  sed -n "s/^$1 //p" "$CLIENT_LOG" | sed -n 1p
}

# alive PID: the process runs (a zombie does not count).
alive() {
  state=$(ps -o stat= -p "$1" 2> /dev/null)
  case "$state" in
    ''|Z*) return 1 ;;
  esac
  return 0
}

# stop_client PID: ends the program and waits for it.
stop_client() {
  terminate "$1"
  rest=
  for p in $AB_PIDS; do
    if [ "$p" != "$1" ]; then
      rest="$rest $p"
    fi
  done
  AB_PIDS=$rest
}

# activate PID: brings the program's own window (the one client found) to
# the front.
activate() {
  eval "win=\$AB_WIN_$1"
  xdotool windowactivate "$win" 2> /dev/null
}

# activate_window WINDOW: the same for a window id (decimal or 0x...).
activate_window() {
  xdotool windowactivate "$1" 2> /dev/null
}

# bar_window_is WINDOW: the bar is for that window (decimal or 0x...).
bar_window_is() {
  [ "$("$inspect" snapshot 2> /dev/null | sed -n 's/^  "window" *: *\([0-9]*\),*$/\1/p')" = "$(printf '%d' "$1")" ]
}

# shows_for STATE WINDOW: one snapshot says the bar is in that state for the
# window.
shows_for() {
  "$inspect" snapshot 2> /dev/null | awk -v state="$1" -v win="$(printf '%d' "$2")" '
    /^  "shows" *:/ { s = $0; gsub(/^[^:]*: *"|",? *$/, "", s); ok_s = (s == state) }
    /^  "window" *:/ { w = $0; gsub(/[^0-9]/, "", w); ok_w = (w + 0 == win + 0) }
    END { exit (ok_s && ok_w) ? 0 : 1 }'
}

# focus_until WINDOW STATE [SECONDS]: activates the window and waits for the
# bar to show STATE for it; asks again only after 2 s without result, because
# the first request is lost while the window manager is still mapping the
# window, and a request every few milliseconds is not what a user does (Menu
# handles every one as a focus change).
focus_until() {
  deadline=$((${3:-15} * 5))
  i=0
  while [ "$i" -lt "$deadline" ]; do
    activate_window "$1"
    j=0
    while [ "$j" -lt 10 ] && [ "$i" -lt "$deadline" ]; do
      if shows_for "$2" "$1"; then
        return 0
      fi
      sleep 0.2
      j=$((j + 1))
      i=$((i + 1))
    done
  done
  note "timeout focusing $1 for state $2"
  return 1
}
# activate_until PID STATE [SECONDS]: focus_until for the program's own window.
activate_until() {
  eval "win=\$AB_WIN_$1"
  focus_until "$win" "$2" "${3:-15}"
}

# settle [SECONDS]: waits until the inspector's event index has not moved for
# 300 ms (at most SECONDS, default 10).
settle() {
  begin=$("$inspect" now)
  last=-1
  since=$begin
  while :; do
    n=$("$inspect" events 1000000000 2> /dev/null | sed -n 's/^ *"next" *: *\([0-9]*\).*/\1/p')
    if [ "$n" != "$last" ]; then
      last=$n
      since=$("$inspect" now)
    fi
    if [ "$(ms_since "$since")" -ge 300 ]; then
      return 0
    fi
    if [ "$(ms_since "$begin")" -ge $((${1:-10} * 1000)) ]; then
      note "settle: events still moving after ${1:-10} s"
      return 1
    fi
    sleep 0.1
  done
}

# record STEP: waits for the bar to settle, then writes STEP.tree, STEP.ppm
# and STEP.time (milliseconds since the scenario started) to the result.
record() {
  settle
  "$inspect" tree > "$AB_RESULT/$1.tree" 2> /dev/null
  "$inspect" grab "$AB_RESULT/$1.ppm" 2> /dev/null
  ms_since "$AB_START" > "$AB_RESULT/$1.time"
  echo "$1" >> "$AB_RESULT/steps"
}

# states_after_first STATE: the bar states recorded after the first time it
# was in STATE, one per line (what flickers when the menu is up).
states_after_first() {
  "$inspect" events 2> /dev/null \
    | sed -n 's/^ *"shows" *: *"\(.*\)",*$/\1/p' \
    | awk -v s="$1" '$0 == s { seen = 1; next } seen { print }'
}

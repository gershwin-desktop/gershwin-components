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
  sweep_programs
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

# wait_for_quietly SECONDS COMMAND...: wait_for without the note on timeout
# (the caller notes the outcome itself).
wait_for_quietly() {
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
  return 1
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

# active_window_is WINDOW: the window manager names WINDOW as the active
# window (decimal or 0x...).
active_window_is() {
  [ "$(xprop -root _NET_ACTIVE_WINDOW 2> /dev/null | sed -n 's/.*window id # \(0x[0-9a-f]*\).*/\1/p' \
      | xargs printf '%d' 2> /dev/null)" = "$(printf '%d' "$1")" ]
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

# bar_uncovered: no window of another program lies over the bar.
bar_uncovered() {
  ! "$inspect" covered > /dev/null 2>&1
}

# uncover: waits up to 5 s for the bar to be free of other programs'
# windows (GIMP maps windows at the top of the screen for a moment while it
# starts), so the grab sees only the bar; notes the window if it stays.
uncover() {
  if ! wait_for_quietly 5 bar_uncovered; then
    note "a window lies over the bar: $("$inspect" covered 2> /dev/null)"
  fi
}

# record STEP: waits for the bar to settle, then writes STEP.tree, STEP.ppm
# and STEP.time (milliseconds since the scenario started) to the result.
record() {
  settle
  uncover
  "$inspect" tree > "$AB_RESULT/$1.tree" 2> /dev/null
  "$inspect" grab "$AB_RESULT/$1.ppm" 2> /dev/null
  ms_since "$AB_START" > "$AB_RESULT/$1.time"
  echo "$1" >> "$AB_RESULT/steps"
}

# menus_after_export: notes how many milliseconds after the last started
# dbusmenu-client exported (its "exported-at" line) the bar first showed its
# window's menus, both on the inspector's clock.  The step times are rounded
# to the scenarios' 0.2 s polling; this is not.
menus_after_export() {
  at=$(sed -n 's/^exported-at //p' "$CLIENT_LOG" | sed -n 1p)
  win=$(printf '%d' "$CLIENT_WIN")
  shown=$("$inspect" lines 2> /dev/null | awk -v w="$win" '
    $2 == "state" && / shows=windowMenus( |$)/ && $0 ~ (" window=" w "( |$)") { print $1; exit }')
  if [ -n "$at" ] && [ -n "$shown" ]; then
    note "menus $(awk -v a="$at" -v b="$shown" 'BEGIN { printf "%d", b - a }') ms after the export"
  else
    note "menus after the export: not measured"
  fi
}

# label_bug ID STEP...: the old Menu's inspector names the source of the
# menus at these steps wrongly (QUIRKS ID); compare leaves the "source"
# lines out of those steps' trees (and says so).
label_bug() {
  id=$1
  shift
  echo "$id $*" >> "$AB_RESULT/label-bug"
}

# states_after_first STATE: the bar states recorded after the first time it
# was in STATE, one per line (what flickers when the menu is up).
states_after_first() {
  "$inspect" events 2> /dev/null \
    | sed -n 's/^ *"shows" *: *"\(.*\)",*$/\1/p' \
    | awk -v s="$1" '$0 == s { seen = 1; next } seen { print }'
}

# ---- The real-program tier (real/NAME.sh, `ab.sh run --real`) ----

# The environment that loads the toolkit modules into GTK and Qt programs
# (Menu/ToolkitModules), as a desktop session sets it.  `program` starts
# programs with it unless AB_NO_TOOLKIT_MODULES=1.
ab_modules=/System/Library/Libraries/appmenu-do
AB_TOOLKIT_ENV="GTK_PATH=$ab_modules GTK_MODULES=gtk-appmenu-do
GIO_EXTRA_MODULES=$ab_modules/gio/modules QT_PLUGIN_PATH=$ab_modules
QT_QPA_PLATFORMTHEME=gad"
# Every program a scene starts carries this mark in its environment, and so
# do its children (Chromium's helpers, GIMP's plug-ins, Terminal's shell),
# so the end of the scene finds them all.
AB_MARK="AB_SCENE=$AB_N.$$"

# skip TEXT: ends the scene as passed, with a note ("skipped: ...").
skip() {
  note "skipped: $*"
  exit 0
}

# program_path NAME: the program's executable (a command on PATH, or a
# GNUstep application in /System/Applications), or nothing.
program_path() {
  if [ -x "/System/Applications/$1.app/$1" ]; then
    echo "/System/Applications/$1.app/$1"
  else
    command -v "$1" 2> /dev/null
  fi
}

# needs NAME...: skips the scene unless every program is installed.  Call it
# before anything is started, so a scene either runs whole or not at all.
needs() {
  for p in "$@"; do
    if [ -z "$(program_path "$p")" ]; then
      skip "$p not installed"
    fi
  done
}

# program NAME ARGS...: starts a real program with the toolkit module
# environment, keeps its output in program-N.log and stops it (and its
# children) when the scene ends.  Sets PROGRAM_PID.  The program's window is
# found with wait_window: real programs open it when they are ready.
program() {
  name=$1
  shift
  bin=$(program_path "$name")
  if [ -z "$bin" ]; then
    skip "$name not installed"
  fi
  AB_PROGRAM_COUNT=$((${AB_PROGRAM_COUNT:-0} + 1))
  PROGRAM_LOG=$AB_RESULT/program-$AB_PROGRAM_COUNT.log
  if [ "${AB_NO_TOOLKIT_MODULES:-0}" = 1 ]; then
    # shellcheck disable=SC2086
    env "$AB_MARK" "$bin" "$@" > "$PROGRAM_LOG" 2>&1 &
  else
    # shellcheck disable=SC2086
    env "$AB_MARK" $AB_TOOLKIT_ENV "$bin" "$@" > "$PROGRAM_LOG" 2>&1 &
  fi
  PROGRAM_PID=$!
  AB_PIDS="$AB_PIDS $PROGRAM_PID"
  return 0
}

# marked_pids: the processes carrying this scene's mark.
marked_pids() {
  for d in /proc/[0-9]*; do
    if { tr '\0' '\n' < "$d/environ"; } 2> /dev/null | grep -qxF "$AB_MARK"; then
      echo "${d#/proc/}"
    fi
  done
}

# sweep_programs: TERM to whatever of the scene's programs is left (children
# whose parent ended first), KILL after 5 s.
sweep_programs() {
  left=$(marked_pids)
  [ -n "$left" ] || return 0
  # shellcheck disable=SC2086
  kill $left 2> /dev/null
  t=0
  while [ -n "$(marked_pids)" ] && [ "$t" -lt 50 ]; do
    sleep 0.1
    t=$((t + 1))
  done
  left=$(marked_pids)
  if [ -n "$left" ]; then
    # shellcheck disable=SC2086
    kill -9 $left 2> /dev/null
  fi
}

# adopt NAME: processes named NAME that run on this scene's display but were
# not started by the scene (Menu launched them, as search does) are stopped
# with the scene's programs.
adopt() {
  for p in $(pgrep -x "$1"); do
    if { tr '\0' '\n' < "/proc/$p/environ"; } 2> /dev/null | grep -qxF "DISPLAY=:$AB_N"; then
      case " $AB_PIDS " in
        *" $p "*) ;;
        *) AB_PIDS="$AB_PIDS $p" ;;
      esac
    fi
  done
}

# window_by_class CLASS [TITLE]: the program's normal window (not a dialog,
# on screen, managed by the window manager) whose WM_CLASS names CLASS
# exactly (either of its two strings) and whose title holds TITLE when
# given.  Prints the newest one.
window_by_class() {
  for w in $(xdotool search --onlyvisible --class "$1" 2> /dev/null; xdotool search --onlyvisible --classname "$1" 2> /dev/null); do
    props=$(xprop -id "$w" WM_CLASS WM_STATE _NET_WM_WINDOW_TYPE WM_TRANSIENT_FOR WM_NAME _NET_WM_NAME 2> /dev/null)
    echo "$props" | grep -q "^WM_CLASS(STRING) = .*\"$1\"" || continue
    echo "$props" | grep -q 'window state: Normal' || continue
    echo "$props" | grep -q '_NET_WM_WINDOW_TYPE_DIALOG' && continue
    echo "$props" | grep -q '^WM_TRANSIENT_FOR(WINDOW): window id' && continue
    if [ -n "${2:-}" ]; then
      echo "$props" | grep -q "NAME.*$2" || continue
    fi
    echo "$w"
  done | sort -n | uniq | tail -n 1
}

# wait_window CLASS [TITLE] [SECONDS]: waits for window_by_class (default
# 60 s: a first start of GIMP or Chromium in a new home takes long) and sets
# WINDOW; skips nothing, a timeout is a note and an empty WINDOW.
wait_window() {
  WINDOW=
  wait_for "${3:-60}" found_window "$1" "${2:-}"
}
found_window() {
  WINDOW=$(window_by_class "$1" "$2")
  [ -n "$WINDOW" ]
}

# window_named PATTERN: a mapped window whose title matches PATTERN (a
# dialog such as GIMP's welcome).
window_named() {
  for w in $(xdotool search --onlyvisible --name "$1" 2> /dev/null); do
    echo "$w"
  done | sort -n | tail -n 1
}

# menu_windows: how many windows of Menu are on screen (the bar, an open
# menu).  By class: GNUstep windows carry no _NET_WM_PID.
menu_windows() {
  xdotool search --onlyvisible --class '^Menu$' 2> /dev/null | wc -l
}

# tree_stable: two trees 300 ms apart are the same (a submenu the program
# fills when it opens has arrived).
tree_stable() {
  a=$("$inspect" tree 2> /dev/null)
  sleep 0.3
  [ "$a" = "$("$inspect" tree 2> /dev/null)" ]
}

# record_tree STEP: like record, but the tree only (no pixels).
record_tree() {
  settle
  wait_for 5 tree_stable
  "$inspect" tree > "$AB_RESULT/$1.tree" 2> /dev/null
  ms_since "$AB_START" > "$AB_RESULT/$1.time"
  echo "$1" >> "$AB_RESULT/steps"
}

# record_top STEP: like record, but the tree of the bar's top level only
# (menu-inspect toptree), for a step whose submenu contents race; the
# scene says why.
record_top() {
  settle
  uncover
  "$inspect" toptree > "$AB_RESULT/$1.tree" 2> /dev/null
  "$inspect" grab "$AB_RESULT/$1.ppm" 2> /dev/null
  ms_since "$AB_START" > "$AB_RESULT/$1.time"
  echo "$1" >> "$AB_RESULT/steps"
}

# record_now STEP: records at once, without waiting for the bar to settle
# (what the user sees at a given moment after a switch).
record_now() {
  "$inspect" tree > "$AB_RESULT/$1.tree" 2> /dev/null
  "$inspect" grab "$AB_RESULT/$1.ppm" 2> /dev/null
  ms_since "$AB_START" > "$AB_RESULT/$1.time"
  echo "$1" >> "$AB_RESULT/steps"
}

# top_level_count: how many titles the bar's menu has (the system menu
# included).
top_level_count() {
  "$inspect" outline 2> /dev/null | grep -c '^[^ ]' | awk '{ print $1 + 1 }'
}

# open_menu INDEX STEP: clicks the INDEX-th title of the bar (0 is the
# system menu, 1 the first menu after it), waits for the menu to open,
# presses Escape, and records the menu tree as STEP (with what the program
# filled in when the menu opened).  The old Menu's inspector does not answer
# while a menu is open (it listens in the default run loop mode only), so
# the tree is read once the menu is closed again.  The pointer goes back to
# where it was, so later grabs of the bar see no highlight.
open_menu() {
  titles=$("$inspect" titles 2> /dev/null)
  count=$(echo "$titles" | grep -c .)
  if [ "$count" != "$(top_level_count)" ]; then
    note "open_menu: $count titles on the bar, the menu has $(top_level_count)"
  fi
  pos=$(echo "$titles" | sed -n "$(($1 + 1))p")
  if [ -z "$pos" ]; then
    note "open_menu: no title $1 on the bar"
    return 1
  fi
  where=$(xdotool getmouselocation --shell 2> /dev/null)
  px=$(echo "$where" | sed -n 's/^X=//p')
  py=$(echo "$where" | sed -n 's/^Y=//p')
  before=$(menu_windows)
  # shellcheck disable=SC2086
  xdotool mousemove ${pos% *} ${pos#* } click 1
  if wait_for 5 more_menu_windows "$before"; then
    # Time for a program that fills the menu when it opens (AboutToShow).
    sleep 1
    echo "opened" > "$AB_RESULT/$2.opened"
  fi
  xdotool key Escape
  if ! wait_for 3 menu_windows_are "$before"; then
    # A menu that takes no key: a second click on its title closes it.
    # shellcheck disable=SC2086
    xdotool mousemove ${pos% *} ${pos#* } click 1
    wait_for 3 menu_windows_are "$before"
  fi
  xdotool mousemove "$px" "$py"
  record_tree "$2"
}
more_menu_windows() {
  [ "$(menu_windows)" -gt "$1" ]
}
menu_windows_are() {
  [ "$(menu_windows)" -le "$1" ]
}

# menu_opened STEP: open_menu saw the menu open.
menu_opened() {
  [ -f "$AB_RESULT/$1.opened" ]
}

# restart_menu: stops this session's Menu and starts the same binary again
# (session.sh menu), as after a crash or an update.
restart_menu() {
  MENU_BINARY=${AB_MENU_BINARY:-} sh "$ab_dir/session.sh" menu "$AB_N" >> "$AB_RESULT/session.log" 2>&1
}

# shows_title_for STATE WINDOW TITLE: the bar is in STATE for WINDOW and
# offers TITLE (the program's own menus have arrived).
shows_title_for() {
  shows_for "$1" "$2" && has_title "$3"
}

# chromium_program: Chromium with a profile of its own in the result
# directory, without first-run pages and without talking to the network
# (no updates, sync or reports), so two runs start the same.
chromium_program() {
  program chromium --user-data-dir="$AB_RESULT/chromium-profile" --no-first-run \
    --no-sandbox --no-default-browser-check --disable-gpu \
    --disable-background-networking --disable-component-update --disable-sync \
    --no-pings --disable-domain-reliability --disable-breakpad \
    --disable-features=Translate,MediaRouter,OptimizationHints about:blank
}

# gimp_welcome_up: GIMP's welcome dialog is on screen (GIMP opens it last
# when it starts with a new home).
gimp_welcome_up() {
  [ -n "$(window_named '^Welcome to GIMP')" ]
}

#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Shared by check-gs-client.sh and check-nomenu-client.sh (sourced, not
# run): a private session on display :$CHECK_DISPLAY with the installed
# Menu (or MENU_BINARY), small helpers to read what its inspector says and
# a line per check.  Only the processes this script started are stopped.

here=$(cd "$(dirname "$0")" && pwd)
ab=$here/../AB
inspect=$ab/obj/menu-inspect
N=${CHECK_DISPLAY:-241}
abroot=${AB_ROOT:-/tmp/ab-session}
work=$(mktemp -d "${TMPDIR:-/tmp}/check-clients.XXXXXX")
pids=
passed=0
failed=0

if [ ! -x "$inspect" ]; then
  echo "check: build $ab first (gmake there): $inspect is missing" >&2
  exit 2
fi
if [ -e "/tmp/.X11-unix/X$N" ]; then
  echo "check: display :$N is in use; stop that session or set CHECK_DISPLAY" >&2
  exit 2
fi

cleanup() {
  for p in $pids; do
    kill "$p" 2>/dev/null
  done
  sh "$ab/session.sh" stop "$N" > /dev/null 2>&1
  rm -rf "$work"
}
trap 'cleanup' EXIT
trap 'exit 130' INT TERM

start_session() {
  sh "$ab/session.sh" start "$N" || {
    echo "check: the session did not start" >&2
    exit 2
  }
  . "$abroot/$N/env.sh"
}

# ok NAME / bad NAME DETAIL: one line per check.
ok() {
  passed=$((passed + 1))
  echo "ok   $1"
}
bad() {
  failed=$((failed + 1))
  echo "FAIL $1 ($2)"
}
# expect NAME CMD...: ok when CMD succeeds.
expect() {
  name=$1
  shift
  if "$@"; then
    ok "$name"
  else
    bad "$name" "$*"
  fi
}

snap() {
  "$inspect" snapshot > "$work/snap.json" 2> "$work/snap.err"
}

# top KEY: a top level value of the last snapshot.
top() {
  sed -n "s/^  \"$1\": \"\{0,1\}\([^\",]*\)\"\{0,1\},\{0,1\}\$/\1/p" "$work/snap.json" | sed -n 1p
}

# has_title TITLE: an item with exactly that title is in the menu.
has_title() {
  grep -q "\"title\": \"$1\"" "$work/snap.json"
}

# disabled_title TITLE: the item is there and disabled.
disabled_title() {
  grep -B1 -A1 "\"title\": \"$1\"" "$work/snap.json" | grep -q '"enabled": 0'
}
enabled_title() {
  has_title "$1" && ! disabled_title "$1"
}

# wait_for SECONDS CMD...: poll CMD every 0.2 s.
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
  return 1
}

# shows_is STATE: a fresh snapshot is in that state.
shows_is() {
  snap && [ "$(top shows)" = "$1" ]
}

# settle: back to the system menu alone, which is where every check starts.
settle() {
  wait_for 40 shows_is systemMenuOnly
}

# window_of PID CLASSNAME: the X window of the program's own window (the
# one that names the class), not the icon or the frame the window manager
# adds.
window_of() {
  for w in $(xdotool search --pid "$1" 2> /dev/null); do
    if xprop -id "$w" WM_CLASS 2> /dev/null | grep -q "\"$2\", \"$2\""; then
      echo "$w"
      return 0
    fi
  done
  return 1
}

activate() {
  xdotool windowactivate "$1" 2> /dev/null
}

# menu_delay_ms MARK: milliseconds from MARK (menu-inspect now) to the first
# menu event for a real window.
menu_delay_ms() {
  "$inspect" events | awk -v mark="$1" '
    /^ *\{/ { time = ""; kind = ""; window = 0 }
    /"time"/ { gsub(/[^0-9.]/, "", $0); time = $0 }
    /"kind"/ { kind = ($0 ~ /"menu"/) ? "menu" : "other" }
    /"window"/ { gsub(/[^0-9]/, "", $0); window = $0 }
    /^ *\}/ { if (kind == "menu" && window != 0 && time + 0 > mark + 0 && !done) {
                printf "%d\n", time - mark; done = 1 } }
    END { if (!done) { exit 1 } }'
}

finish() {
  echo "$passed passed, $failed failed"
  [ "$failed" -eq 0 ]
}

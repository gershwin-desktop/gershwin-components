#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Starts gs-client RUNS times (default 100), each crashing CRASH_MS ms
# after its start (default 1200), while Menu asks it for its menu, and
# checks that the Menu the session started is still the one that runs.
# A GNUstep program starts a Menu again when it finds none, so whether
# the inspector answers says nothing: the pid does.  Menu crashed about
# once in 60 before its Distributed Objects moved to one thread (QUIRKS
# S07); this run checks it stays so.
#
#   sh check-crash-stress.sh     (CHECK_DISPLAY=241, RUNS, CRASH_MS)

. "$(dirname "$0")/check-common.sh"
client=$here/gs-client.app/gs-client
[ -x "$client" ] || { echo "check: build gs-client first" >&2; exit 2; }
runs=${RUNS:-100}

start_session
settle || bad "start: system menu alone" "$(top shows)"
menupid=$(cat "$abroot/$N/menu.pid")

r=0
while [ "$r" -lt "$runs" ]; do
  r=$((r + 1))
  "$client" -crashAfterMs "${CRASH_MS:-1200}" > /dev/null 2>&1 &
  p=$!
  pids="$pids $p"
  wait "$p" 2> /dev/null
  sleep 0.5
  if ! kill -0 "$menupid" 2> /dev/null; then
    break
  fi
done

menu_alive() {
  kill -0 "$menupid" 2> /dev/null
}
expect "Menu runs on after $r crashed programs" menu_alive
expect "Menu still answers" snap
finish

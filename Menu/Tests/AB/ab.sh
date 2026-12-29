#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The scenario runner: runs scenarios against a Menu binary, each in a
# private session of its own, and checks what each one expects.
#
#   sh ab.sh list [--real]
#   sh ab.sh run [--real] BINARY OUTDIR [scenario...]
#
# Without --real the stand-in scenarios of scenarios/ run (what CI runs);
# with --real the scenes of real/, which use the real programs installed on
# this machine (a scene whose program is missing is skipped).
#
# `run` writes OUTDIR/SCENARIO/ (STEP.tree, STEP.ppm, STEP.time, steps,
# notes, expects, verdicts, status, the logs) and prints what each `expect`
# of the scenario came to.  See README.md.
#
# Environment: AB_DISPLAY (default 243), AB_ROOT (session scratch directory,
# default /tmp/ab-session), AB_TIMEOUT (seconds per scenario, default 180),
# AB_EXTRAS=1 (Menu with its status items; session.sh reads it).
#
# Exit status: 0 when nothing failed.  An expect that does not hold (FAIL)
# and a scenario that did not run make it nonzero.

here=$(cd "$(dirname "$0")" && pwd)
inspect=$here/obj/menu-inspect
display=${AB_DISPLAY:-243}
abroot=${AB_ROOT:-/tmp/ab-session}
limit=${AB_TIMEOUT:-180}
export AB_ROOT=$abroot

usage() {
  echo "usage: $0 list [--real] | run [--real] BINARY OUTDIR [scenario...]" >&2
  exit 64
}

# The tier: scenarios/ (stand-ins) or real/ (real programs, --real).
tier=scenarios
take_tier() {
  if [ "${1:-}" = --real ]; then
    tier=real
    return 0
  fi
  return 1
}

# real/protocols.sh measures which source serves each program and is run
# by itself, not as a scene.
all_scenarios() {
  for f in "$here/$tier"/*.sh; do
    case "$f" in
      */real/protocols.sh) ;;
      *) basename "$f" .sh ;;
    esac
  done
}

check_ready() {
  if [ ! -x "$inspect" ]; then
    echo "ab.sh: build $here first (gmake there): $inspect is missing" >&2
    exit 2
  fi
  case "$display" in
    ''|*[!0-9]*) echo "ab.sh: AB_DISPLAY must be a number" >&2; exit 64 ;;
  esac
  if [ -e "/tmp/.X11-unix/X$display" ]; then
    echo "ab.sh: display :$display is in use; stop that session first" >&2
    exit 2
  fi
}

# check_binary BINARY
check_binary() {
  if [ ! -x "$1" ]; then
    echo "ab.sh: $1 is not an executable" >&2
    exit 64
  fi
}

# check_names NAME...: every name is a scenario.
check_names() {
  for s in "$@"; do
    if [ ! -f "$here/$tier/$s.sh" ]; then
      echo "ab.sh: no scenario named $s in $tier/ (ab.sh list)" >&2
      exit 64
    fi
  done
}

# run_scenario BINARY RESULT NAME: one session for one scenario; the status
# of the run goes into RESULT/status ("ok", "exit N", "timeout", "no session").
run_scenario() {
  binary=$1
  result=$2
  name=$3
  rm -rf "$result"
  mkdir -p "$result"
  # A session of its own: nothing of the scenario before (the home with the
  # defaults Menu wrote, the D-Bus names) is left, which QUIRKS S02 shows to
  # matter.
  rm -rf "${abroot:?}/$display"
  if ! MENU_BINARY=$binary sh "$here/session.sh" start "$display" > "$result/session.log" 2>&1; then
    echo "no session" > "$result/status"
    sh "$here/session.sh" stop "$display" >> "$result/session.log" 2>&1
    return 1
  fi
  # AB_MENU_BINARY lets a scene start the same Menu again (menu-restart).
  AB_N=$display AB_RESULT=$result AB_MENU_BINARY=$binary \
    sh "$here/$tier/$name.sh" > "$result/scenario.log" 2>&1 &
  spid=$!
  # The watchdog is a process of this script; it ends by itself when the
  # scenario is done (a plain sleep would outlive it and hold the output
  # pipe of whoever runs this script).
  (
    ticks=0
    while [ "$ticks" -lt $((limit * 5)) ] && [ ! -f "$result/done" ]; do
      sleep 0.2
      ticks=$((ticks + 1))
    done
    if [ ! -f "$result/done" ]; then
      echo timeout > "$result/timeout"
      kill "$spid" 2> /dev/null
    fi
  ) &
  wpid=$!
  wait "$spid"
  rc=$?
  : > "$result/done"
  wait "$wpid" 2> /dev/null
  if [ -f "$result/timeout" ]; then
    echo "timeout" > "$result/status"
  elif [ "$rc" -ne 0 ]; then
    echo "exit $rc" > "$result/status"
  else
    echo ok > "$result/status"
  fi
  cp "$abroot/$display/menu.log" "$result/menu.log" 2> /dev/null
  sh "$here/session.sh" stop "$display" >> "$result/session.log" 2>&1
  return 0
}

# verdicts RESULT: "pass"/"fail" of every expect as "ok NAME" or "FAIL NAME",
# one per line.
verdicts() {
  while IFS= read -r line; do
    kind=${line%% *}
    what=${line#* }
    if [ "$kind" = pass ]; then
      echo "ok $what"
    else
      echo "FAIL $what"
    fi
  done < "$1/expects"
}

# report NAME RESULT: prints the verdicts and notes of one run, adds to
# $failures.
report() {
  name=$1
  result=$2
  status=$(cat "$result/status" 2> /dev/null)
  if [ "$status" != ok ]; then
    echo "$name: FAIL scenario did not complete (${status:-no status})"
    failures=$((failures + 1))
  fi
  verdicts "$result" > "$result/verdicts"
  while IFS= read -r line; do
    echo "$name: $line"
    case "$line" in
      FAIL*) failures=$((failures + 1)) ;;
    esac
  done < "$result/verdicts"
  while IFS= read -r line; do
    echo "$name: note: $line"
  done < "$result/notes"
}

cmd_run() {
  take_tier "${1:-}" && shift
  [ $# -ge 2 ] || usage
  binary=$1
  outdir=$2
  shift 2
  check_binary "$binary"
  check_ready
  names=${*:-$(all_scenarios)}
  # shellcheck disable=SC2086
  check_names $names
  failures=0
  for s in $names; do
    run_scenario "$binary" "$outdir/$s" "$s"
    report "$s" "$outdir/$s"
  done
  echo "run: $failures failed"
  [ "$failures" -eq 0 ]
}

case "${1:-}" in
  list) shift; take_tier "${1:-}"; all_scenarios ;;
  run) shift; cmd_run "$@" ;;
  *) usage ;;
esac

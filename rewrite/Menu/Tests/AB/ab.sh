#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The A/B runner (rewrite/Menu/PLAN.md, R0.5): runs scenarios against a Menu
# binary, each in a private session of its own, and compares two binaries.
#
#   sh ab.sh list [--real]
#   sh ab.sh run [--real] [--old|--new] BINARY OUTDIR [scenario...]
#   sh ab.sh compare [--real] OLD_BINARY NEW_BINARY [scenario...]
#
# Without --real the stand-in scenarios of scenarios/ run (what CI runs);
# with --real the scenes of real/, which use the real programs installed on
# this machine (a scene whose program is missing is skipped).
#
# `run` writes OUTDIR/SCENARIO/ (STEP.tree, STEP.ppm, STEP.time, steps,
# notes, expects, bug, status, the logs) and prints what each `expect` of the
# scenario came to.  `compare` runs both binaries into a scratch directory
# and prints one line per scenario and step: same, same but explained
# (grabs of different widths equal on the common width, or only the source
# labels of a step the scenario marks with `label_bug`), differs by a known
# bug, or differs.  See README.md.
#
# Environment: AB_DISPLAY (default 243), AB_ROOT (session scratch directory,
# default /tmp/ab-session), AB_TIMEOUT (seconds per scenario, default 180),
# AB_KEEP=1 (keep the scratch directory of `compare`), AB_EXTRAS=1 (Menu with
# its status items; session.sh reads it).
#
# Exit status: 0 when nothing failed.  FAIL (an expect that does not hold on
# the new Menu, or on the old one in a scenario without a bug mark), a
# scenario that did not run, and a difference no known bug explains make it
# nonzero; XFAIL and XPASS never do.

here=$(cd "$(dirname "$0")" && pwd)
inspect=$here/obj/menu-inspect
display=${AB_DISPLAY:-243}
abroot=${AB_ROOT:-/tmp/ab-session}
limit=${AB_TIMEOUT:-180}
export AB_ROOT=$abroot

usage() {
  echo "usage: $0 list [--real] | run [--real] [--old|--new] BINARY OUTDIR [scenario...]" >&2
  echo "       $0 compare [--real] OLD_BINARY NEW_BINARY [scenario...]" >&2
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

# real/protocols.sh measures (R0.6) and is run by itself, not as a scene.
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

# verdict ROLE BUG RESULT: "pass"/"fail" of every expect into one word per
# line: "ok NAME", "FAIL NAME", "XFAIL NAME" or "XPASS NAME".  A bug mark
# turns a failure on the old Menu into XFAIL and a pass into XPASS.
verdicts() {
  role=$1
  bugid=$2
  while IFS= read -r line; do
    kind=${line%% *}
    what=${line#* }
    if [ -n "$bugid" ] && [ "$role" = old ]; then
      if [ "$kind" = pass ]; then
        echo "XPASS $what"
      else
        echo "XFAIL $what"
      fi
    elif [ "$kind" = pass ]; then
      echo "ok $what"
    else
      echo "FAIL $what"
    fi
  done < "$3/expects"
}

# status_bad RESULT: the run did not complete.
status_bad() {
  [ "$(cat "$1/status" 2> /dev/null)" != ok ]
}

# report ROLE NAME RESULT: prints the verdicts and notes of one run, adds
# to $failures.
report() {
  role=$1
  name=$2
  result=$3
  if status_bad "$result"; then
    echo "$name: FAIL scenario did not complete on the $role Menu ($(cat "$result/status" 2> /dev/null))"
    failures=$((failures + 1))
  fi
  bugid=$(cat "$result/bug" 2> /dev/null)
  verdicts "$role" "$bugid" "$result" > "$result/verdicts"
  while IFS= read -r line; do
    echo "$name: $line ($role)"
    case "$line" in
      FAIL*) failures=$((failures + 1)) ;;
    esac
  done < "$result/verdicts"
  while IFS= read -r line; do
    echo "$name: note: $line ($role)"
  done < "$result/notes"
}

cmd_run() {
  take_tier "${1:-}" && shift
  role=new
  case "${1:-}" in
    --old) role=old; shift ;;
    --new) role=new; shift ;;
  esac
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
    report "$role" "$s" "$outdir/$s"
  done
  echo "run: $failures failed"
  [ "$failures" -eq 0 ]
}

# time_of RESULT STEP: the recorded milliseconds.
time_of() {
  cat "$1/$2.time" 2> /dev/null || echo "-"
}

# label_bug_of RESULT_OLD RESULT_NEW STEP: the QUIRKS id a scenario gave
# with `label_bug ID STEP...` for STEP, or nothing.
label_bug_of() {
  cat "$1/label-bug" "$2/label-bug" 2> /dev/null \
    | awk -v step="$3" '{ for (i = 2; i <= NF; i++) if ($i == step) { print $1; exit } }'
}

# step_list RESULT_OLD RESULT_NEW: the steps of both, old order first.
step_list() {
  { cat "$1/steps" 2> /dev/null; cat "$2/steps" 2> /dev/null; } | awk '!seen[$0]++'
}

cmd_compare() {
  take_tier "${1:-}" && shift
  [ $# -ge 2 ] || usage
  old=$1
  new=$2
  shift 2
  check_binary "$old"
  check_binary "$new"
  check_ready
  names=${*:-$(all_scenarios)}
  # shellcheck disable=SC2086
  check_names $names
  scratch=$(mktemp -d "${TMPDIR:-/tmp}/ab-compare.XXXXXX")
  failures=0
  steps_same=0
  steps_known=0
  steps_explained=0
  steps_diff=0
  count=0
  for s in $names; do
    count=$((count + 1))
    run_scenario "$old" "$scratch/old/$s" "$s"
    run_scenario "$new" "$scratch/new/$s" "$s"
    ro=$scratch/old/$s
    rn=$scratch/new/$s
    report old "$s" "$ro"
    report new "$s" "$rn"
    bugid=$(cat "$ro/bug" 2> /dev/null)
    [ -n "$bugid" ] || bugid=$(cat "$rn/bug" 2> /dev/null)
    # A known bug explains a difference only while the new Menu passes.
    new_passes=1
    if status_bad "$rn" || grep -q '^FAIL' "$rn/verdicts" 2> /dev/null; then
      new_passes=0
    fi
    for step in $(step_list "$ro" "$rn"); do
      times="(old $(time_of "$ro" "$step") ms, new $(time_of "$rn" "$step") ms)"
      known=
      detail=
      if [ ! -f "$ro/$step.tree" ] || [ ! -f "$rn/$step.tree" ]; then
        detail="tree differs: step recorded on one side only"
      else
        t=$("$inspect" same "$ro/$step.tree" "$rn/$step.tree")
        # The old inspector names the source of a step's menus wrongly
        # (label_bug in the scenario): the trees without their "source"
        # lines decide.
        labelbug=$(label_bug_of "$ro" "$rn" "$step")
        if [ -n "$t" ] && [ -n "$labelbug" ]; then
          grep -v '"source" *:' "$ro/$step.tree" > "$scratch/old.tree"
          grep -v '"source" *:' "$rn/$step.tree" > "$scratch/new.tree"
          if [ -z "$("$inspect" same "$scratch/old.tree" "$scratch/new.tree")" ]; then
            known="${known:+$known; }source labels only (known bug $labelbug)"
            t=
          fi
        fi
        # A step recorded as a tree only (an open menu) has no pixels.
        if [ -f "$ro/$step.ppm" ] && [ -f "$rn/$step.ppm" ]; then
          p=$("$inspect" same "$ro/$step.ppm" "$rn/$step.ppm")
          # Exit 3: grabs of different widths, equal on the common width.
          # The grab ends where the status items begin by the widths each
          # inspector reports; the old one reports some items' title width,
          # MenuNext the whole item's, so the old grab reaches into the
          # items and only the common width is the bar's own part on both.
          if [ $? -eq 3 ]; then
            known="${known:+$known; }grab widths differ, $p"
            p=
          fi
        elif [ -f "$ro/$step.ppm" ] || [ -f "$rn/$step.ppm" ]; then
          p="recorded on one side only"
        else
          p=
        fi
        [ -z "$t" ] || detail="tree differs: $t"
        if [ -n "$p" ]; then
          detail="${detail:+$detail; }pixels differ: $p"
        fi
      fi
      if [ -z "$detail" ] && [ -n "$known" ]; then
        echo "$s $step: same but explained differences: $known $times"
        steps_explained=$((steps_explained + 1))
      elif [ -z "$detail" ]; then
        echo "$s $step: same $times"
        steps_same=$((steps_same + 1))
      elif [ -n "$bugid" ] && [ "$new_passes" = 1 ]; then
        echo "$s $step: differs (known bug $bugid): $detail $times"
        steps_known=$((steps_known + 1))
      else
        echo "$s $step: $detail $times"
        steps_diff=$((steps_diff + 1))
        failures=$((failures + 1))
      fi
    done
  done
  echo "compare: $count scenarios, $steps_same steps same, $steps_explained same but explained," \
    "$steps_known differ by a known bug, $steps_diff differ unexplained, $failures failures"
  if [ "$failures" -eq 0 ] && [ "${AB_KEEP:-0}" != 1 ]; then
    rm -rf "${scratch:?}"
  else
    echo "compare: results kept in $scratch"
  fi
  [ "$failures" -eq 0 ]
}

case "${1:-}" in
  list) shift; take_tier "${1:-}"; all_scenarios ;;
  run) shift; cmd_run "$@" ;;
  compare) shift; cmd_compare "$@" ;;
  *) usage ;;
esac

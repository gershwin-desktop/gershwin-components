#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The performance baseline (rewrite/Menu/PLAN.md, R0.7): measures one Menu
# binary in a private session (../AB/session.sh) and writes OUTDIR/perf.json
# and the logs.  Any Menu with the inspector (-MenuInspectorEnabled YES) is
# measured the same way.  See README.md.
#
#   sh perf.sh BINARY OUTDIR
#
# Environment: PERF_DISPLAY (default 245), AB_ROOT (session scratch
# directory, default /tmp/perf-session), PERF_LONG=1 (an hour of storm for
# the memory reading instead of 10 minutes), and for trying things out
# PERF_STARTS, PERF_SWITCHES, PERF_GAP_MS, PERF_IDLE_S, PERF_STORM_S,
# PERF_STORM_GAP_MS, PERF_SOAK_S.

here=$(cd "$(dirname "$0")" && pwd)
ab=$here/../AB
display=${PERF_DISPLAY:-245}
export AB_ROOT=${AB_ROOT:-/tmp/perf-session}

if [ $# -ne 2 ]; then
  echo "usage: $0 BINARY OUTDIR" >&2
  exit 64
fi
binary=$1
outdir=$2
if [ ! -x "$binary" ]; then
  echo "perf.sh: $binary is not an executable" >&2
  exit 64
fi
for f in "$here/obj/perf-tool" "$ab/obj/menu-inspect" "$here/../Clients/obj/nomenu-client" \
         "$here/../Clients/obj/dbusmenu-client" "$here/../Clients/gs-client.app/gs-client"; do
  if [ ! -x "$f" ]; then
    echo "perf.sh: $f is missing (gmake in Perf, AB and Clients)" >&2
    exit 2
  fi
done
case "$display" in
  ''|*[!0-9]*) echo "perf.sh: PERF_DISPLAY must be a number" >&2; exit 64 ;;
esac
if [ -e "/tmp/.X11-unix/X$display" ]; then
  echo "perf.sh: display :$display is in use; stop that session first" >&2
  exit 2
fi

mkdir -p "$outdir/logs"
outdir=$(cd "$outdir" && pwd)
values=$outdir/values
: > "$values"
: > "$outdir/logs/notes"

stop_session() {
  sh "$ab/session.sh" stop "$display" >> "$outdir/logs/session.log" 2>&1
}
trap 'stop_session' EXIT
trap 'exit 130' INT TERM

rm -rf "${AB_ROOT:?}/$display"
if ! MENU_BINARY=$binary sh "$ab/session.sh" start "$display" > "$outdir/logs/session.log" 2>&1; then
  echo "perf.sh: the session did not start (see $outdir/logs/session.log)" >&2
  exit 2
fi

# $0 of the inner script names a file in ../AB/scenarios: lib.sh finds its
# directory from it.
AB_N=$display AB_RESULT=$outdir/logs PERF_HERE=$here PERF_VALUES=$values \
  PERF_BINARY=$binary sh -c '. "$1"' "$ab/scenarios/perf" "$here/perf-run.sh" \
  > "$outdir/logs/run.log" 2>&1
rc=$?
stop_session
trap - EXIT

# val NAME: a number from the values, or null.
val() {
  v=$(sed -n "s/^$1 //p" "$values" | sed -n 1p)
  case "$v" in
    ''|none) echo null ;;
    *) echo "$v" ;;
  esac
}

# switch_obj NAME
switch_obj() {
  printf '{ "median": %s, "p95": %s, "count": %s, "missed": %s, "missed_wm": %s }' \
    "$(val "switch_ms.$1.median")" "$(val "switch_ms.$1.p95")" \
    "$(val "switch_ms.$1.count")" "$(val "switch_ms.$1.missed")" \
    "$(val "switch_ms.$1.missed_wm")"
}

notes=$(sed 's/\\/\\\\/g; s/"/\\"/g; s/^/    "/; s/$/",/' "$outdir/logs/notes" | sed '$ s/,$//')
if [ "$(val dbus_messages_per_switch)" = null ]; then
  dbusline=
else
  dbusline="  \"dbus_messages_per_switch\": $(val dbus_messages_per_switch),"
fi

{
  echo "{"
  echo "  \"binary\": \"$binary\","
  echo "  \"date\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\","
  echo "  \"complete\": $([ "$rc" -eq 0 ] && echo true || echo false),"
  echo "  \"start_to_bar_ms\": $(val start_to_bar_ms),"
  echo "  \"start_to_first_menu_ms\": $(val start_to_first_menu_ms),"
  echo "  \"start_to_bar_samples\": [$(sed -n 's/^start_to_bar_ms.samples //p' "$values" | sed 's/miss/null/g')],"
  echo "  \"start_to_first_menu_samples\": [$(sed -n 's/^start_to_first_menu_ms.samples //p' "$values" | sed 's/miss/null/g')],"
  echo "  \"switch_ms\": {"
  echo "    \"native\": $(switch_obj native),"
  echo "    \"dbusmenu\": $(switch_obj dbusmenu),"
  echo "    \"added\": $(switch_obj added)"
  echo "  },"
  [ -n "$dbusline" ] && echo "$dbusline"
  echo "  \"idle_wakeups_60s\": $(val idle_wakeups_60s),"
  echo "  \"idle_involuntary_60s\": $(val idle_involuntary_60s),"
  echo "  \"idle_cpu_ticks_60s\": $(val idle_cpu_ticks_60s),"
  echo "  \"storm_cpu_ticks\": $(val storm_cpu_ticks),"
  echo "  \"storm_wakeups\": $(val storm_wakeups),"
  echo "  \"rss_kb_start\": $(val rss_kb_start),"
  echo "  \"rss_kb_after_storm\": $(val rss_kb_after_storm),"
  echo "  \"storm_seconds\": $(val storm_seconds),"
  echo "  \"storm_switches\": $(val storm_switches),"
  echo "  \"ticks_per_second\": $(val ticks_per_second),"
  echo "  \"notes\": ["
  [ -n "$notes" ] && echo "$notes"
  echo "  ]"
  echo "}"
} > "$outdir/perf.json"

cat "$outdir/perf.json"
if [ "$rc" -ne 0 ]; then
  echo "perf.sh: the measurements did not complete (exit $rc, see $outdir/logs/run.log)" >&2
  exit 1
fi
exit 0

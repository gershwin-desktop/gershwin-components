#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The measurements of perf.sh, run inside the session perf.sh started.  Not
# run by hand: perf.sh starts it through `sh -c` with $0 set to a name in
# ../AB/scenarios, because ../AB/lib.sh (the stand-ins, focusing, stopping
# with TERM then KILL) finds its directory from $0.
#
# Environment from perf.sh: AB_N, AB_ROOT, AB_RESULT (the log directory),
# PERF_HERE, PERF_VALUES (the file the numbers go to, "NAME VALUE" lines),
# PERF_BINARY and the PERF_* settings.

. "$PERF_HERE/../AB/lib.sh"

tool=$PERF_HERE/obj/perf-tool
sess=$AB_ROOT/$AB_N
logs=$AB_RESULT
values=$PERF_VALUES
starts=${PERF_STARTS:-5}
switches=${PERF_SWITCHES:-200}
gap=${PERF_GAP_MS:-500}
idle_s=${PERF_IDLE_S:-60}
storm_s=${PERF_STORM_S:-30}
storm_gap=${PERF_STORM_GAP_MS:-50}
if [ "${PERF_LONG:-0}" = 1 ]; then
  soak_s=${PERF_SOAK_S:-3600}
else
  soak_s=${PERF_SOAK_S:-600}
fi
# One read of the inspector per batch: Menu keeps its last 2000 events, and
# 50 switches stay well below that even at a dozen events each.
batch=50

value() {
  echo "$1 $2" >> "$values"
}

menu_pid() {
  cat "$sess/menu.pid"
}

# extra PID: a helper of this script, stopped with the stand-ins at the end.
extra() {
  AB_PIDS="$AB_PIDS $1"
}

# next_index: the inspector's next event index.
next_index() {
  "$inspect" events 1000000000 2> /dev/null | sed -n 's/^ *"next" *: *\([0-9]*\).*/\1/p'
}

# bar_events FILE...: "TIME KIND WINDOW" of every "menu" and "focus" event
# in inspector answers, in order.
bar_events() {
  awk '
    /^ *\{ *$/ { time = ""; kind = ""; window = "" }
    /"time" *:/ { t = $0; sub(/^[^:]*: */, "", t); sub(/,? *$/, "", t); time = t }
    /"kind" *:/ { k = $0; sub(/^[^:]*: *"/, "", k); sub(/".*/, "", k); kind = k }
    /"window" *:/ { w = $0; gsub(/[^0-9]/, "", w); window = w }
    /^ *\},? *$/ { if ((kind == "menu" || kind == "focus") && time != "") { print time, kind, window } kind = "" }
  ' "$@"
}

# latencies SWITCHES EVENTS: per switch the milliseconds from its start to
# the first menu event for its window before the next switch.  A switch
# without one is "miss-wm" when the window manager is to blame: the last
# focus Menu saw before the next switch was another window (the activation
# was dropped or undone), or the bar already showed the window (the switch
# before never happened, so nothing had to change).  Else "miss": the window
# was active and the bar showed another one.
latencies() {
  awk -v sf="$1" '
    BEGIN { n = 0; while ((getline line < sf) > 0) { split(line, f, " "); n++; st[n] = f[1]; sw[n] = f[2] } }
    { t = $1 + 0; kind = $2; w = $3
      while (j < n && st[j + 1] + 0 <= t) { j++ }
      if (kind == "menu") { shown = w }
      if (j == 0) { next }
      if (kind == "focus") { last[j] = w }
      shownat[j] = shown
      if (kind == "menu" && !done[j] && w == sw[j]) { lat[j] = t - st[j]; done[j] = 1 } }
    END { for (i = 1; i <= n; i++) {
            if (!(i in shownat)) { shownat[i] = (i > 1) ? shownat[i - 1] : "" }
            if (done[i]) { printf "%.3f\n", lat[i] }
            else if (last[i] != sw[i] || shownat[i] == sw[i]) { print "miss-wm" }
            else { print "miss" } } }
  ' "$2"
}

# stats FILE PREFIX: median, 95th percentile (nearest rank), count and misses
# of a latency list into the values.
stats() {
  misses=$(grep -cx 'miss' "$1")
  wm=$(grep -cx 'miss-wm' "$1")
  grep -v '^miss' "$1" | sort -n | awk -v p="$2" '
    { v[++n] = $1 }
    END {
      if (n == 0) { exit }
      med = (n % 2) ? v[(n + 1) / 2] : (v[n / 2] + v[n / 2 + 1]) / 2
      r = int(0.95 * n); if (r < 0.95 * n) { r++ }
      printf "%s.median %.1f\n%s.p95 %.1f\n%s.count %d\n", p, med, p, v[r], p, n
    }' >> "$values"
  value "$2.missed" "$misses"
  value "$2.missed_wm" "$wm"
}
# menu_alive LABEL: notes when the Menu this run measures is gone or was
# replaced (a GNUstep program starts a new Menu when it finds none).
menu_alive() {
  if ! alive "$(menu_pid)"; then
    value "menu_gone_after_$1" 1
    note "Menu ($(menu_pid)) is gone after $1"
    return 1
  fi
  return 0
}

# ---- start to bar, start to first menu --------------------------------

phase_starts() {
  client nomenu-client --class Perfstart
  win=$CLIENT_WIN
  cpid=$CLIENT_PID
  focus_until "$win" addedMenu 15
  windec=$(printf '%d' "$win")
  : > "$logs/starts"
  i=1
  while [ "$i" -le "$starts" ]; do
    terminate "$(menu_pid)"
    rm -f "$sess/bar.ready"
    "$tool" bar "$sess/bar.ready" 20 > "$sess/bar.out" 2> "$logs/bar-$i.err" &
    bp=$!
    k=0
    while [ ! -f "$sess/bar.ready" ] && [ "$k" -lt 100 ]; do
      sleep 0.05
      k=$((k + 1))
    done
    # The same status items as ../AB/session.sh starts Menu with (none
    # unless AB_EXTRAS=1): a restart without the empty list would show the
    # default items, so the starts would measure another bar than the rest
    # of the run, and the items' refreshes would add to the numbers.
    if [ "${AB_EXTRAS:-0}" = 1 ]; then
      "$tool" exec "$sess/start.time" "$PERF_BINARY" -MenuInspectorEnabled YES \
        > "$sess/menu.log" 2>&1 &
    else
      "$tool" exec "$sess/start.time" "$PERF_BINARY" -MenuInspectorEnabled YES \
        -GSMenuExtraEnabled '()' > "$sess/menu.log" 2>&1 &
    fi
    echo $! > "$sess/menu.pid"
    wait "$bp"
    t0=$(cat "$sess/start.time")
    tb=$(cat "$sess/bar.out")
    # The first menu for the program's window: one inspector read a second
    # at most (the inspector answers only once the bar is up).
    tm=
    k=0
    while [ -z "$tm" ] && [ "$k" -lt 20 ]; do
      sleep 1
      "$inspect" events > "$logs/start-$i.events" 2> /dev/null
      tm=$(bar_events "$logs/start-$i.events" | awk -v w="$windec" '$2 == "menu" && $3 == w { print $1; exit }')
      k=$((k + 1))
    done
    awk -v a="$t0" -v b="$tb" -v c="$tm" 'BEGIN {
      printf "%s %s\n", (b == "") ? "miss" : sprintf("%.1f", b - a),
                        (c == "") ? "miss" : sprintf("%.1f", c - a) }' >> "$logs/starts"
    i=$((i + 1))
  done
  cp "$sess/menu.log" "$logs/menu-start.log"
  stop_client "$cpid"
  for col in 1 2; do
    name=start_to_bar_ms
    [ "$col" = 2 ] && name=start_to_first_menu_ms
    awk -v c="$col" '{ print $c }' "$logs/starts" | grep -v miss | sort -n | awk -v p="$name" '
      { v[++n] = $1 }
      END { if (n > 0) { printf "%s %.1f\n", p, (n % 2) ? v[(n + 1) / 2] : (v[n / 2] + v[n / 2 + 1]) / 2 } }' >> "$values"
    value "$name.samples" "$(awk -v c="$col" '{ printf "%s%s", (NR > 1 ? "," : ""), $c }' "$logs/starts")"
  done
}

# ---- focus change to new menu ----------------------------------------

# run_switches NAME STATE WIN1 WIN2: 200 switches in batches, then the
# latencies into the values as switch_ms.NAME.
run_switches() {
  name=$1
  state=$2
  w1=$3
  w2=$4
  focus_until "$w2" "$state" 15
  focus_until "$w1" "$state" 15
  sleep 1
  : > "$logs/switch-$name.log"
  : > "$logs/switch-$name.events"
  idx=$(next_index)
  left=$switches
  # The first switch goes to the window not active now.
  a=$w2
  b=$w1
  while [ "$left" -gt 0 ]; do
    n=$batch
    [ "$n" -gt "$left" ] && n=$left
    "$tool" switch "$gap" "$n" "$a" "$b" >> "$logs/switch-$name.log"
    if [ $((n % 2)) = 1 ]; then
      t=$a
      a=$b
      b=$t
    fi
    "$inspect" events "$idx" > "$logs/batch.events" 2> /dev/null
    cat "$logs/batch.events" >> "$logs/switch-$name.events"
    nidx=$(sed -n 's/^ *"next" *: *\([0-9]*\).*/\1/p' "$logs/batch.events")
    if [ -n "$nidx" ] && [ $((nidx - idx)) -gt 2000 ]; then
      note "switch $name: events lost in a batch ($((nidx - idx)) noted)"
    fi
    [ -n "$nidx" ] && idx=$nidx
    left=$((left - n))
  done
  bar_events "$logs/switch-$name.events" > "$logs/switch-$name.bar"
  latencies "$logs/switch-$name.log" "$logs/switch-$name.bar" > "$logs/switch-$name.ms"
  stats "$logs/switch-$name.ms" "switch_ms.$name"
}

# The system defaults set NSUseRunningCopy, so a second GNUstep program of
# the same name would hand over to the first and end; with NO it runs as
# "gs-clientCopy1".
phase_switch_native() {
  client gs-client -NSUseRunningCopy NO
  p1=$CLIENT_PID
  w1=$CLIENT_WIN
  client gs-client -NSUseRunningCopy NO
  p2=$CLIENT_PID
  w2=$CLIENT_WIN
  run_switches native windowMenus "$w1" "$w2"
  stop_client "$p1"
  stop_client "$p2"
}

phase_switch_dbusmenu() {
  client dbusmenu-client --title "Perf One"
  p1=$CLIENT_PID
  w1=$CLIENT_WIN
  client dbusmenu-client --title "Perf Two"
  p2=$CLIENT_PID
  w2=$CLIENT_WIN
  monitor=
  if command -v dbus-monitor > /dev/null 2>&1; then
    focus_until "$w2" windowMenus 15
    focus_until "$w1" windowMenus 15
    dbus-monitor --session > "$logs/dbus-monitor.log" 2>&1 &
    monitor=$!
    extra "$monitor"
    sleep 1
    before=$(grep -cE '^(method call|method return|signal|error) ' "$logs/dbus-monitor.log")
  fi
  run_switches dbusmenu windowMenus "$w1" "$w2"
  if [ -n "$monitor" ]; then
    after=$(grep -cE '^(method call|method return|signal|error) ' "$logs/dbus-monitor.log")
    terminate "$monitor"
    awk -v a="$before" -v b="$after" -v n="$switches" \
      'BEGIN { printf "dbus_messages_per_switch %.2f\n", (b - a) / n }' >> "$values"
  else
    value dbus_messages_per_switch none
    note "dbus-monitor is not installed: no D-Bus message count"
  fi
  stop_client "$p1"
  stop_client "$p2"
}

phase_switch_added() {
  client nomenu-client --class Perfalpha
  p1=$CLIENT_PID
  w1=$CLIENT_WIN
  client nomenu-client --class Perfbeta
  p2=$CLIENT_PID
  w2=$CLIENT_WIN
  run_switches added addedMenu "$w1" "$w2"
  stop_client "$p1"
  stop_client "$p2"
}

# ---- idle, storm, memory ---------------------------------------------

phase_idle_storm() {
  wins=
  for k in 1 2 3; do
    client gs-client -NSUseRunningCopy NO
    wins="$wins $CLIENT_WIN"
    [ "$k" = 1 ] && first=$CLIENT_WIN
  done
  for k in 1 2 3; do
    client nomenu-client --class "Perfidle$k"
    wins="$wins $CLIENT_WIN"
  done
  for k in 1 2; do
    client dbusmenu-client --title "Perf Idle $k"
    wins="$wins $CLIENT_WIN"
  done
  focus_until "$first" windowMenus 15
  sleep 5
  "$tool" sample "$(menu_pid)" "$idle_s" > "$logs/idle.sample"
  value idle_wakeups_60s "$(sed -n 's/^wakeups //p' "$logs/idle.sample")"
  value idle_cpu_ticks_60s "$(sed -n 's/^ticks //p' "$logs/idle.sample")"
  value idle_involuntary_60s "$(sed -n 's/^involuntary //p' "$logs/idle.sample")"
  value idle_threads_lost "$(sed -n 's/^threads_lost //p' "$logs/idle.sample")"
  value ticks_per_second "$(sed -n 's/^ticks_per_second //p' "$logs/idle.sample")"
  menu_alive idle

  value rss_kb_start "$(sed -n 's/^rss_kb //p' "$logs/idle.sample")"
  count=$((soak_s * 1000 / storm_gap))
  # shellcheck disable=SC2086
  "$tool" switch "$storm_gap" "$count" $wins > "$logs/storm.log" &
  sp=$!
  extra "$sp"
  "$tool" sample "$(menu_pid)" "$storm_s" > "$logs/storm.sample"
  value storm_cpu_ticks "$(sed -n 's/^ticks //p' "$logs/storm.sample")"
  value storm_wakeups "$(sed -n 's/^wakeups //p' "$logs/storm.sample")"
  wait "$sp"
  value storm_switches "$(wc -l < "$logs/storm.log" | tr -d ' ')"
  sleep 5
  "$tool" stat "$(menu_pid)" > "$logs/after-storm.stat"
  value rss_kb_after_storm "$(sed -n 's/^rss_kb //p' "$logs/after-storm.stat")"
  value storm_seconds "$soak_s"
  menu_alive storm
}

: > "$values"
phase_starts
menu_alive starts
phase_switch_native
menu_alive native
phase_switch_dbusmenu
menu_alive dbusmenu
phase_switch_added
menu_alive added
phase_idle_storm
cp "$sess/menu.log" "$logs/menu.log"

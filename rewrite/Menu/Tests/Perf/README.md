# The performance baseline (R0.7)

Measures a Menu binary the same way every time and keeps the old Menu's
numbers (`baseline.json`) as the bar the rewrite has to clear. Everything
runs in a private session of `../AB/session.sh` (dummy Xorg, D-Bus, window
manager, Menu with `-MenuInspectorEnabled YES`) on display :245, with the
stand-ins of `../Clients`. Needs only what the system has: a POSIX shell,
awk, `xdotool`, `xprop`, libX11, the GNUstep tools and, for the D-Bus count,
`dbus-monitor`. No Python, jq or new packages.

Build first: `gmake` here (the helper `perf-tool`), in `../AB`
(`menu-inspect`) and in `../Clients`.

    sh perf.sh BINARY OUTDIR          writes OUTDIR/perf.json and OUTDIR/logs
    sh compare.sh OLD NEW             old, new and new/old per number
    sh compare.sh --baseline A.json B.json > baseline.json

`compare.sh` takes a `perf.json`, a `baseline.json` (its `mean`) or a
binary (measured with `perf.sh` first) on either side; the rewrite is
checked with `sh compare.sh baseline.json /path/to/new/Menu`. Lower is
better for every number, so a ratio above 1 is a regression.

Settings: `PERF_DISPLAY` (default 245), `AB_ROOT` (default
`/tmp/perf-session`), `PERF_LONG=1` (an hour of storm before the memory
reading, as PLAN.md asks, instead of 10 minutes). For trying the scripts
out: `PERF_STARTS`, `PERF_SWITCHES`, `PERF_GAP_MS`, `PERF_IDLE_S`,
`PERF_STORM_S`, `PERF_STORM_GAP_MS`, `PERF_SOAK_S`. A full run takes about
17 minutes.

## What is measured

All times are `CLOCK_MONOTONIC` milliseconds, the clock of the inspector's
events, so a time taken by `perf-tool` and an event time of Menu subtract.

| Number | How |
| --- | --- |
| `start_to_bar_ms` | median of 5 starts. A nomenu-client window is active; Menu is stopped (TERM, KILL after 5 s) and started again by `perf-tool exec`, which notes the time and then becomes Menu (same pid). `perf-tool bar` watches the root window and notes when a top-level window of type dock with a top strut is mapped |
| `start_to_first_menu_ms` | the same starts: the first inspector `menu` event for the active window (inspector read once a second after the bar is up; the event carries its own time) |
| `switch_ms.native/dbusmenu/added` | two gs-client, two dbusmenu-client, two nomenu-client (added menus); 200 alternating `xdotool windowactivate` 500 ms apart (`perf-tool switch`, which notes the time just before xdotool starts). Latency: the first `menu` event for that window before the next switch; median and 95th percentile (nearest rank). A switch without such an event is `missed_wm` when the window manager is to blame (the last focus Menu saw before the next switch was another window, or the bar already showed the target because the switch before was dropped), else `missed`: the window was active and the bar showed another one, a fault of Menu. The inspector is read once per 50 switches: it keeps 2000 events and the old Menu notes about 14 per switch |
| `dbus_messages_per_switch` | `dbus-monitor --session` during the 200 DBusMenu switches: every method call, return, signal and error on the bus, divided by 200 (left out with a note when dbus-monitor is missing) |
| `idle_wakeups_60s`, `idle_cpu_ticks_60s` | 8 stand-ins open (3 gs-client, 3 nomenu-client, 2 dbusmenu-client), a gs-client active, 5 s of quiet, then 60 s: voluntary context switches summed over Menu's threads (`/proc/PID/task/*/status`; the main thread's `/proc/PID/status` alone misses the worker threads) and utime + stime from `/proc/PID/stat` (clock ticks, `ticks_per_second`). `idle_involuntary_60s` is the involuntary switches |
| `storm_cpu_ticks`, `storm_wakeups` | the first 30 s of a storm: activating the 8 windows in turn every 50 ms |
| `rss_kb_start`, `rss_kb_after_storm` | VmRSS before the storm and 5 s after 10 minutes of it (`PERF_LONG=1`: an hour); growth means a leak |

`complete` is false and `notes` says why when something did not work (a
stand-in without a window, events lost, Menu gone).

## Things found while making it

- The system defaults set `NSUseRunningCopy`: a second GNUstep program of
  the same name hands over to the first and ends. The second gs-client
  runs with `-NSUseRunningCopy NO` (it registers as `gs-clientCopy1`).
- The old Menu ignores SIGTERM now and then (QUIRKS S08 for programs): the
  start loop then waits the 5 s before SIGKILL. This does not touch the
  numbers, the clock starts at the new start.
- Each switch, the old Menu notes about 9 `focus` events before the new
  state. Between two programs with added menus it passes through
  `nothing` and `systemMenuOnly` (with a `menu` event for window 0) on
  every switch; the latency counts to the `menu` event of the new window,
  past that. Native and DBusMenu switches go straight to the new state.
- The old Menu calls `ListNames` on the bus every 5 s; at 500 ms per switch
  that is 0.2 messages per switch, which is all `dbus_messages_per_switch`
  shows: once loaded, a DBusMenu window's menu is not fetched again on a
  switch.

## Baseline and noise

`baseline.json` holds two full runs of the installed old Menu (made with
`sh compare.sh --baseline RUN1/perf.json RUN2/perf.json > baseline.json`),
their mean and the spread per number. On 2026-12-16 (spread in brackets):

| Number | Run 1 | Run 2 | Spread |
| --- | --- | --- | --- |
| start_to_bar_ms | 210.9 | 228.1 | 7.8 % |
| start_to_first_menu_ms | 214.9 | 236.7 | 9.7 % |
| switch_ms native median / p95 | 45.5 / 51.4 | 45.6 / 52.0 | 0.2 / 1.2 % |
| switch_ms dbusmenu median / p95 | 45.6 / 53.8 | 45.2 / 53.3 | 0.9 / 0.9 % |
| switch_ms added median / p95 | 47.7 / 52.1 | 47.8 / 53.8 | 0.2 / 3.2 % |
| dbus_messages_per_switch | 0.20 | 0.20 | 0 % |
| idle_wakeups_60s | 643 | 617 | 4.1 % |
| idle_cpu_ticks_60s | 18 | 16 | 11.8 % |
| idle_involuntary_60s | 18 | 4 | 127 % |
| storm_cpu_ticks (30 s) | 468 | 472 | 0.9 % |
| rss_kb_start | 65160 | 65284 | 0.2 % |
| rss_kb_after_storm (10 min) | 83164 | 83856 | 0.8 % |

Every median is within 10 % between the runs. The noisier numbers:

- `start_to_*`: one start in five can take 100 ms longer (264 and 344 ms
  against about 210) when the machine is busy (other agents' builds and
  sessions); the median of five absorbs most of it, but the median itself
  still moves by up to 10 %.
- `idle_cpu_ticks_60s` is a count of 10 ms ticks in the teens, so one tick
  is 6 %; `idle_involuntary_60s` is a handful of preemptions that depend
  entirely on the machine's load: read it as "near zero", never as a ratio.
- `idle_wakeups_60s` (about 10 a second) depends on how many periods of
  Menu's timers (menu extras, the 5 s D-Bus name poll) fall into the window.
- The switch percentiles are steady to a few percent; the switches are
  500 ms apart, so they never queue.
- `missed_wm`: 0 to 2 switches in 200, always a pair: one activation that
  the window manager carries out about 500 ms late, so the next one is
  undone. Not a fault of Menu, and left out of the latencies.

The old Menu's resident memory grows by about 18 MB (28 %) over ten
minutes of storm (12000 switches), the same in both runs. Whether it keeps
growing is what `PERF_LONG=1` (an hour) shows.

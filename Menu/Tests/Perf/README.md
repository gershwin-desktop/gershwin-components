# The performance suite

Measures a Menu binary the same way every time and keeps Menu's numbers
(`baseline.json`), so a change that makes Menu slower, busier or bigger
shows as a ratio above 1 against them. Everything runs in a private
session of `../AB/session.sh` (dummy Xorg, D-Bus, window
manager, Menu with `-MenuInspectorEnabled YES`) on display :245, with the
stand-ins of `../Clients`. Needs only what the system has: a POSIX shell,
awk, `xdotool`, `xprop`, libX11, the GNUstep tools and, for the D-Bus count,
`dbus-monitor`. No Python, jq or new packages.

Build first: `gmake` here (the helper `perf-tool`), in `../AB`
(`menu-inspect`) and in `../Clients`.

    sh perf.sh BINARY OUTDIR          writes OUTDIR/perf.json and OUTDIR/logs
    sh compare.sh BEFORE AFTER        before, after and after/before per number
    sh compare.sh --baseline A.json B.json > baseline.json

`compare.sh` takes a `perf.json`, a `baseline.json` (its `mean`) or a
binary (measured with `perf.sh` first) on either side; a change is
checked with `sh compare.sh baseline.json /path/to/Menu.app/Menu`. Lower is
better for every number, so a ratio above 1 is a regression.

Settings: `PERF_DISPLAY` (default 245), `AB_ROOT` (default
`/tmp/perf-session`), `PERF_LONG=1` (an hour of storm before the memory
reading instead of 10 minutes, to tell a leak from a cache filling up).
For trying the scripts out: `PERF_STARTS`, `PERF_SWITCHES`, `PERF_GAP_MS`, `PERF_IDLE_S`,
`PERF_STORM_S`, `PERF_STORM_GAP_MS`, `PERF_SOAK_S`. A full run takes about
17 minutes.

## What is measured

All times are `CLOCK_MONOTONIC` milliseconds, the clock of the inspector's
events, so a time taken by `perf-tool` and an event time of Menu subtract.

| Number | How |
| --- | --- |
| `start_to_bar_ms` | median of 5 starts. A nomenu-client window is active; Menu is stopped (TERM, KILL after 5 s) and started again by `perf-tool exec`, which notes the time and then becomes Menu (same pid). `perf-tool bar` watches the root window and notes when a top-level window of type dock with a top strut is mapped |
| `start_to_first_menu_ms` | the same starts: the first inspector `menu` event for the active window (inspector read once a second after the bar is up; the event carries its own time) |
| `switch_ms.native/dbusmenu/added` | two gs-client, two dbusmenu-client, two nomenu-client (added menus); 200 alternating `xdotool windowactivate` 500 ms apart (`perf-tool switch`, which notes the time just before xdotool starts). Latency: the first `menu` event for that window before the next switch; median and 95th percentile (nearest rank). A switch without such an event is `missed_wm` when the window manager is to blame (the last focus Menu saw before the next switch was another window, or the bar already showed the target because the switch before was dropped), else `missed`: the window was active and the bar showed another one, a fault of Menu. The inspector is read once per 50 switches: it keeps 2000 events |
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
- Each switch, Menu notes one `focus`, one `state` and one `menu` event
  and goes straight to the new state, for all three kinds of program;
  between two GNUstep programs it also notes about two `registered`
  events (Menu takes in the program's menu again). 50 switches are
  far below the 2000 events the inspector keeps.
- `dbus_messages_per_switch` is 0: once loaded, a DBusMenu window's menu
  is not fetched again on a switch, and Menu polls nothing on the bus
  (dbus-monitor saw only its own name).

## Baseline and noise

`baseline.json` holds two full runs of Menu built from this tree (made
with `sh compare.sh --baseline RUN1/perf.json RUN2/perf.json >
baseline.json`), their mean and the spread per number. On 2026-12-29, in
the Debian build root, on a machine shared with other builds and sessions:

| Number | Run 1 | Run 2 | Spread |
| --- | --- | --- | --- |
| start_to_bar_ms | 93.8 | 109.0 | 15.0 % |
| start_to_first_menu_ms | 108.2 | 124.9 | 14.3 % |
| switch_ms native median / p95 | 8.2 / 11.0 | 9.0 / 11.0 | 9.3 / 0 % |
| switch_ms dbusmenu median / p95 | 6.8 / 8.5 | 7.3 / 8.9 | 7.1 / 4.6 % |
| switch_ms added median / p95 | 6.9 / 8.6 | 7.3 / 9.1 | 5.6 / 5.6 % |
| dbus_messages_per_switch | 0.00 | 0.00 | - |
| idle_wakeups_60s | 127 | 124 | 2.4 % |
| idle_cpu_ticks_60s | 2 | 2 | 0 % |
| idle_involuntary_60s | 0 | 0 | - |
| storm_cpu_ticks (30 s) | 316 | 338 | 6.7 % |
| rss_kb_start | 59348 | 59424 | 0.1 % |
| rss_kb_after_storm (10 min) | 59300 | 59384 | 0.1 % |

No switch was missed in either run (`missed` and `missed_wm` 0 of 200 for
every kind). The noisier numbers:

- `start_to_*`: the five starts of a run lie within about 25 ms of each
  other, and the median moves with the machine's load (15 ms between the
  two runs); a ratio below about 1.2 says nothing.
- The switch medians are single milliseconds, so 0.5 ms is already 7 %;
  the switches are 500 ms apart, so they never queue.
- `idle_cpu_ticks_60s` is a count of 10 ms ticks (2 in a minute), so one
  tick more is a ratio of 1.5: read it as "near zero", never as a ratio,
  and the same for `idle_involuntary_60s`, a handful of preemptions that
  depend on the machine's load.
- `idle_wakeups_60s` (about 2 a second) depends on how many periods of
  Menu's timers fall into the minute.
- `missed_wm`, when it is not 0, is a pair of switches: one activation the
  window manager carries out about 500 ms late, so the next one is undone.
  Not a fault of Menu, and left out of the latencies.

Menu's resident memory does not grow over ten minutes of storm (12000
switches): about 59 MB before and after in both runs. Whether that holds
for longer is what `PERF_LONG=1` (an hour) shows.

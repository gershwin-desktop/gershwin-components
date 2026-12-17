# Differences between the old Menu and MenuNext (card V1)

The switch readiness check of PLAN "Phase 7: switch": every scenario of
both A/B tiers compared with status items off and on, the performance
numbers of Tests/Perf for both Menus, and each difference sorted into
intended (with its QUIRKS row), regression (with a guess at the module),
flaky (with its rate) or cannot run.

## What was run

- Tree: `rewrite` at 404b04d2 (S1 to S13), built from a copy in the Debian
  chroot. Installed to SYSTEM: libStatusBar, libBacklightBackend, the old
  Menu from this tree's `Menu/` (with dev's fixes and the inspector's
  `source` field), MenuNext and its twelve status item bundles. Nothing
  landed in /Local. The S39 fix (04090c1a) came after this build: the
  gs-crash rows are of a MenuNext without it.
- `ab.sh compare` of `Menu.app/Menu` against `MenuNext.app/MenuNext` on
  display :243, each tier with `AB_EXTRAS` unset (status items off) and
  `AB_EXTRAS=1`: 37 stand-in scenarios, 14 real-program scenes (every
  program the scenes need is installed). Then every scenario with a
  difference that is not the inspector's `source` label was run three more
  times with status items off (gedit, gimp, terminal-windowless,
  menu-restart, dbusmenu-late-export-3000, dbusmenu-late-export-600): five
  runs each in all.
- `Tests/Perf/perf.sh` on display :245, old and new in turn, two runs each,
  twice: once as the script was, once after a fix of the script (below).
  The A/B runs on :243 ran at the same time as the first round and part of
  the second; both Menus saw the same load, as the runs alternated.

## How to read the A/B results

`ab.sh compare` reports 15 (off) and 81 (on) unexplained differences in
the stand-in tier and 13 and 42 in the real tier. Nearly all of them are
one of two things that a user does not see:

- **Inspector label.** The tree's `"source"` key names where a top-level
  menu came from. The two inspectors label two cases differently, though
  the menus, their items, states and the pixels are the same:
  - the application menu that Menu builds for Quit (a D-Bus or toolkit
    module program whose Quit was moved, and the added menu of
    `dbusmenu-no-quit`): the old inspector says `"menu"` (Menu's own), the
    new one names the program's source (`dbusmenu`, `toolkitModule`). The
    new side labels every top-level menu after the first with the shown
    source (`MBNoteSources` in `Sources/main.m`).
  - after a pushed change (`gs-change-menu` after) the old inspector loses
    its labels (`"menu"` for every menu of the program), the new one keeps
    `gnustep`; in `terminal-windowless` (windowless step) the old labels the
    system menu `gnustep`, the new `menu`.
  These are rows "same (label)" below. Either side's labeling can be made
  to agree with a small change in the inspector or MenuNext's
  `MBNoteSources`; neither changes what the bar shows.
- **Grab width with status items on.** `menu-inspect grab` leaves out the
  status items by the widths each inspector reports. The old inspector
  reports an item's title width, MenuNext the whole item's width, so with
  `AB_EXTRAS=1` the grabs are 1522 and 1334 px wide (1422 and 1194 in
  `status-items` with the player) and every step "differs: size differs".
  Compared on the common width, every such step is equal to the pixel. A
  screenshot of both bars with their items (CPU, RAM, build monitor, bell,
  WLAN, sound, clock in the chroot) shows the same items in the same order
  and spacing. The same happens in `status-items` with them off (that
  scenario turns them on after its first step).

Since R1 neither counts as a difference:

- MenuNext leaves the application menu that Menu built for Quit unnamed
  (`MBNoteSources` skips nodes of role application menu), so its inspector
  says `"menu"` there as the old one does.
- The old inspector's lost labels after a pushed change are an old Menu
  bug (QUIRKS S45). `gs-change-menu` marks its after step with
  `label_bug S45 after`; `ab.sh compare` compares that step's trees
  without their `"source"` lines and reports "same but explained".
- `menu-inspect same` compares grabs of the same height on their common
  width and exits 3 when they are equal there; `ab.sh compare` reports
  such a step "same but explained" (grab widths differ).

The stand-in tier with status items off now reads `37 scenarios, 87 steps
same, 2 same but explained, 0 differ by a known bug, 0 differ unexplained,
0 failures` and exits 0 (the explained steps: gs-change-menu after, S45;
status-items player, grab widths 1422 against 1194 px). The real tier and
`AB_EXTRAS=1` were not run again for R1.

With these two set aside, the results are:

| | Stand-in tier (37) | Real tier (14) | All (51) |
| --- | --- | --- | --- |
| same | 32 | 10 | 42 |
| intended | 3 | 1 | 4 |
| regression | 2 | 0 | 2 |
| flaky | 0 | 3 | 3 |
| cannot run here | 0 | 0 | 0 |

"same" includes the scenarios whose only differences are the inspector
label and the grab width. Each result row below holds for status items off
and on unless the row says otherwise. Every `expect` held on both sides in
every run, except `gs-search-action` (S25, XFAIL on the old side as
marked) and the old Menu's hang in `terminal-windowless` (below).

## Results, stand-in tier (`Tests/AB/scenarios`)

| Scenario | Steps | Status items off | Status items on | Result |
| --- | --- | --- | --- | --- |
| bar-geometry | (expects only) | same | same | same |
| dbusmenu-children | start, shown | shown: label | shown: label; grab width | same (label) |
| dbusmenu-default | start, shown | shown: label | shown: label; grab width | same (label) |
| dbusmenu-focus-juggle | start, shown | shown: label | shown: label; grab width | same (label) |
| dbusmenu-focus-juggle-early | start, shown | shown: label | shown: label; grab width | same (label) |
| dbusmenu-late-export-3000 | start, shown | shown: label; menus 1.16 to 1.27 s later | the same | fixed by R1: same in 5 of 5 runs, menus 2 to 51 ms after the export against 49 to 88 ms |
| dbusmenu-late-export-600 | start, shown | shown: label; menus 0.25 s later | the same | fixed by R1: same in 5 of 5 runs, menus 42 to 47 ms after the export against 23 to 76 ms |
| dbusmenu-layout-update | start, before, after | before, after: label | the same; grab width | same (label) |
| dbusmenu-no-quit | start, shown | shown: label | shown: label; grab width | same (label) |
| dbusmenu-no-quit-key | start, shown, after | shown: label | the same; grab width | same (label) |
| dbusmenu-props-only | start, shown | shown: label | shown: label; grab width | same (label) |
| dbusmenu-quit-key | start, shown, after | shown, after: label | the same; grab width | same (label) |
| gs-change-menu | start, before, after | after: label | the same; grab width | same (label) |
| gs-crash | start, before, after | same; bar back 1,204 ms old, 43 ms new | same; 1,195 ms old, 48 ms new | intended (S04) |
| gs-default | start, shown | same | grab width | same |
| gs-file-first | start, shown | same | grab width | same |
| gs-info-submenu | start, shown | same | grab width | same |
| gs-menu-keyboard | start, shown, chosen | same | grab width | same |
| gs-no-quit | start, shown | same | grab width | same |
| gs-quit-key | start, shown, after | same | grab width | same |
| gs-search-action | start, shown, chosen | same; old XFAIL "the box and its results closed" | the same | intended (S25) |
| gs-shortcut | start, shown, keys | same | grab width | same |
| gs-slow-menu | start, shown | same | grab width | same |
| gs-two-windows | start, first, second | same | grab width | same |
| gs-windowless | start, shown | same | grab width | same |
| nomenu-class | start, shown | same | grab width | same |
| nomenu-default | start, shown | same | grab width | same |
| nomenu-desktop-entry | start, shown | same | grab width | same |
| nomenu-dialog | start, dialog, main | same | grab width | same |
| nomenu-entry-removed | start, with-entry, without-entry | same | grab width | same |
| nomenu-generic-class | start, shown | same | grab width | same |
| nomenu-helper-windows | start, shown | same | grab width | same |
| nomenu-quit-key | start, shown, after | same | grab width | same |
| nomenu-quit-unanswered | start, shown, after | same | grab width | same |
| search-launch | start, shown, launched | same; launched from the desktop entry (new) or the PATH command (old) | the same | intended (Q325, Q326) |
| status-items | start, player | player: grab width | the same | same (all expects on both; 8 of 8 item menus opened) |
| takeover | start, before, other, again | same | grab width | same |

## Results, real-program tier (`Tests/AB/real`)

| Scene | Steps | Status items off | Status items on | Result |
| --- | --- | --- | --- | --- |
| chromium | start, shown, firstmenu | shown, firstmenu: label | the same; grab width | same (label) |
| chromium-again | start, first, xterm, again | first, again: label | the same; grab width | same (label) |
| desktop | start, terminal, desktop | same | grab width | same |
| featherpad | start, shown | shown: label | the same; grab width | same (label) |
| gedit | start, other, early, shown | other: old showed gedit's menus while xterm was in front (1 run) | same | flaky, old side, 1 of 5 runs |
| gimp | start, shown | shown: label; 4,660 pixels | the same | flaky, both sides: pixels differ in 3 of 4 comparable runs |
| gimp-dialog | start, other, dialog | dialog: label | the same; grab width | same (label) |
| menu-restart | start, before, terminal, after | before, after: label; old lost a check mark | the same | intended (S18) |
| quit-menuless | start, shown, after | same | grab width | same |
| switch-storm | start, before, after | before, after: label | the same; grab width | same (label) |
| terminal | start, shown, appmenu | same | grab width | same |
| terminal-new-window | start, first, second | same | grab width | same |
| terminal-windowless | start, terminal, gedit, windowless | windowless: label | old Menu hung, scenario timed out | flaky, old side: hung in 1 of 5 runs |
| xterm | start, shown, appmenu | same | grab width | same |

## Intended differences

| Scenario | Step | Old | New | QUIRKS | Why the new is better |
| --- | --- | --- | --- | --- | --- |
| gs-search-action | chosen | Return pressed right after typing chooses the result, then the box comes back with the query selected (XFAIL "the box and its results closed") | the box closes and stays closed; every expect holds | S25 | the program gets the keyboard back at once instead of a box that reopens for 16 s |
| gs-crash | after | the bar is back to the system menu 1.2 s after the program died | 43 to 48 ms | S04 (and S07, S39) | the dead program's menus leave the bar at once. This MenuNext predates the S39 fix; gs-crash passed in all four compares |
| search-launch | launched | the program is started as a Run result (the command on Menu's PATH), with no arguments | started from its desktop entry (`--from-entry`), the command result left out | Q325, Q326 (S27, S28) | a program with a desktop entry starts as its entry says, and is offered once |
| menu-restart | after (note) | after Menu restarts, GIMP's View > Color Management > Black Point Compensation has lost its check mark (4 of 5 runs); the scene then waits 10 s for the menus to be as before (after step at 25 s against 11 s) | the mark is kept (5 of 5) | S18 | the program's menus come back as they were |

Not differences, but noted while comparing:

- nomenu-dialog (Q026), nomenu-quit-key, gs-quit-key, dbusmenu-no-quit-key,
  nomenu-entry-removed, takeover: the same result, the new Menu 0.6 to
  3.6 s sooner at the last step (times are reported, never compared).
- status-items: Battery, Brightness and Bluetooth show in neither Menu (no
  backlight, battery or bluetoothctl in the chroot).

## Regressions

| Scenario | What differs | Module guess |
| --- | --- | --- |
| dbusmenu-late-export-3000 | Fixed by R1. A program that exports its D-Bus menu 3 s after its window shows got its menus 1.16 to 1.27 s later than with the old Menu: MenuNext read at registration and retried 0.2, 0.4, 0.8, 1.6 and 3.2 s later, then never again, and a focus report of the same window is no event, so it never asked on its own. The old Menu reads every 0.1 s for 1.5 s after each focus event (AppMenuWidget's wait for a window's menus, `getMenuForWindow` with a GetLayout each time), and the scenario activates the window again every 2 s while no menus show. MenuNext now reads every 0.05 s while the window is in front, for at most 10 s each time it comes forward (`-windowCameForward:`), and by the backoff otherwise. | DBusMenu source: `Sources/DBus/MBDBusMenuSource.m` `-refused:`, `-windowCameForward:` (Q155) |
| dbusmenu-late-export-600 | Fixed by R1: the same cause with a 0.6 s export (menus 0.22 to 0.29 s later before). | as above |
| (perf) idle CPU | `idle_cpu_ticks_60s` 7 and 8 against 4 and 4 (ratio 1.88). With every status item hidden (`-GSMenuExtraEnabled '()'`, inspector: `"hidden": 1`), the WLAN item still runs nmcli every 10 s (99 calls in a 16 minute perf run, 4 in 35 s in a session of its own); a thread is started and ends in each idle minute. The old Menu loads no disabled extra. | Status items: `StatusItems/WLAN/WLANStatusItem.m` refresh, or the host (`Sources/StatusItems/MBStatusItemsHost.m`) hiding items without the `visible` change `StatusItemRefresh` follows. |
| (perf) first menu after start | Fixed by R1. `start_to_first_menu_ms` was 153 and 162 against 145 and 153: the first menu followed the bar by 55 to 66 ms against 3 to 7 ms. The X thread's first focus report waited on the main run loop until the rest of the start was done (the status items' bundles alone took about 50 ms), and the first program name read the desktop entries (about 23 ms). Now the first report is handled right after the X thread starts (`-[MBXThread deliverFirstReportWithin:]`, at most 0.25 s), the rest starts after it, and the names are read on a thread while AppKit starts (`-[MBAppNames prepare]`). After R1: 116.7 and 135.8 ms against 157.0 and 171.0 (below). | `Sources/main.m`, `Sources/X/MBXThread.m`, `Sources/Core/MBAppNames.m` |
| (perf) memory | Fixed (see Memory). `rss_kb_start` 62956 and 63140 against 59232 and 59308 (+3.7 MB, ratio 1.06); after R1 +5.4 MB. Not the status item bundles: the Clock made its date formatters at load, which loads ICU's calendar data (+3.0 MB), and about 2 MB of the start's freed heap stayed resident. With both fixed, 8 s after start: 58000 and 58100 KB against 58108 and 58228. | `StatusItems/Clock/ClockStatusItem.m`, `Sources/main.m`, `Sources/System/MBLifecycle.m` |

Old Menu bug found here, for a QUIRKS row (suggested S44): the old Menu
deadlocked in `terminal-windowless` with status items on (1 of 5 runs of
the scene, never on MenuNext). Command-Space search chose Terminal, which
`AppMenuWidget -openApplicationBundle:` launches on a detached thread
(Q393): that thread's `-[NSWorkspace launchApplication:]` posted
`NSWorkspaceWillLaunchApplicationNotification` through the distributed
notification center and waited for a Distributed Objects port lock, while
the main thread, connecting to the pasteboard server in the reply mode,
handled an X event that posts `NSApplicationDidResignActiveNotification`
and waited for the notification center's lock. The bar stopped answering
for good (33 minutes until the scenario was stopped; `menu-inspect`
waited the whole time, its 10 s limit did not apply). The backtrace is in
the run's notes (`old-menu-hang-bt.txt`, not in the repository).

## Flaky

| Scenario | Side | Rate | What |
| --- | --- | --- | --- |
| gimp (shown) | both | a light 466x10 px band at x 818 to 1284 at the bar's bottom edge: old 4 of 5 runs, new 3 of 5; the grabs differ in 3 of 4 runs where both were comparable | a GIMP window lying at the bar's lower edge while GIMP starts (README "Stability"); `menu-inspect covered` does not see it. menu-restart's before step had it once (old, 1 of 5) |
| gedit (other) | old | 1 of 5 | the old Menu showed gedit's added menu when the scene recorded xterm in front; the final steps were the same. Probably gedit focused late by the window manager, as in terminal-windowless before its fix |
| terminal-windowless | old | 1 of 5 (status items on) | the deadlock above; the scenario timed out and the compare could not go on until the hung `menu-inspect` was stopped |

## Cannot run here

Nothing. Every program of the real tier is installed in the chroot. Not
measurable here: the Battery, Brightness and Bluetooth items (no hardware
or bluetoothctl), so `status-items` checks them as "not shown" on both
sides.

## Performance

`Tests/Perf/perf.sh`, two runs per Menu, alternating old and new, with the
fixed `perf-run.sh` (below). Spread is |run 1 - run 2| / mean. Lower is
better; a ratio above 1 is worse. These tables (V1 and "After R1")
predate the memory fixes (the Clock's formatters made on first open, the
trim 3 s after start, see Memory); the numbers of the final build are in
"V2 (final)".

| Number | Old run 1 | Old run 2 | Old spread | New run 1 | New run 2 | New spread | New/old |
| --- | --- | --- | --- | --- | --- | --- | --- |
| start_to_bar_ms | 141.3 | 148.9 | 5.2 % | 90.5 | 96.7 | 6.6 % | 0.65 |
| start_to_first_menu_ms | 144.6 | 152.8 | 5.5 % | 153.3 | 162.4 | 5.8 % | 1.06 |
| switch_ms native median | 41.3 | 42.1 | 1.9 % | 6.3 | 6.9 | 9.1 % | 0.16 |
| switch_ms native p95 | 42.9 | 44.6 | 3.9 % | 9.2 | 9.4 | 2.2 % | 0.21 |
| switch_ms dbusmenu median | 40.8 | 42.9 | 5.0 % | 5.1 | 6.1 | 17.9 % | 0.13 |
| switch_ms dbusmenu p95 | 42.5 | 46.0 | 7.9 % | 6.1 | 7.5 | 20.6 % | 0.15 |
| switch_ms added median | 41.8 | 45.1 | 7.6 % | 5.1 | 6.0 | 16.2 % | 0.13 |
| switch_ms added p95 | 44.3 | 49.6 | 11.3 % | 6.2 | 8.2 | 27.8 % | 0.15 |
| switch_ms missed (each kind) | 0 | 0 | - | 0 | 0 | - | - |
| dbus_messages_per_switch | 0.21 | 0.21 | 0 % | 0 | 0 | 0 % | 0.00 |
| idle_wakeups_60s | 349 | 353 | 1.1 % | 210 | 221 | 5.1 % | 0.61 |
| idle_cpu_ticks_60s | 4 | 4 | 0 % | 7 | 8 | 13.3 % | 1.88 |
| idle_involuntary_60s | 0 | 0 | - | 0 | 0 | - | - |
| storm_cpu_ticks (30 s) | 245 | 296 | 18.9 % | 186 | 241 | 25.8 % | 0.79 |
| storm_wakeups | 50653 | 50413 | 0.5 % | 36543 | 36359 | 0.5 % | 0.72 |
| rss_kb_start | 59232 | 59308 | 0.1 % | 62956 | 63140 | 0.3 % | 1.06 |
| rss_kb_after_storm (10 min) | 59420 | 59452 | 0.1 % | 63636 | 63824 | 0.3 % | 1.07 |

`missed_wm` (switches the window manager carried out late, left out of the
latencies): old 0/2/4 and 0/2/6 (native/dbusmenu/added), new 0/1/0 and
0/0/0. Every run was complete, with no notes.

Against PLAN's "every perf number equal or better": switching is 6 to 8
times faster, the bar is up a third sooner, a switch sends no D-Bus
message, idle and storm wakeups are lower. Worse are `idle_cpu_ticks_60s`
(1.88, 3 to 4 ticks of 10 ms a minute, the hidden WLAN item's polling is
the likely cause), `rss_kb_*` (1.06 to 1.07, a constant 3.7 MB) and
`start_to_first_menu_ms` (1.06, within the spread, but the bar-to-menu
gap is consistent). See Regressions.

The old Menu built from this tree no longer grows under the storm (+0.2 MB
in ten minutes; `baseline.json` of the earlier installed Menu has +18 MB,
QUIRKS S16) and is quieter at idle than `baseline.json` (4 ticks and 350
wakeups against 16 to 18 and 617 to 643), so `baseline.json` is no longer
the old Menu of this tree; compare against fresh old runs.

### After R1

`Tests/Perf/perf.sh` on :245, two full runs each, nothing building
meanwhile: the old Menu as installed, MenuNext built from 57e6d45f with
R1's start order (S14's libStatusBar through the binary's RPATH; a shell
wrapper with LD_PRELOAD added about 100 ms to every start, so it was not
used).

| Number | Old run 1 | Old run 2 | New run 1 | New run 2 | New/old (means) |
| --- | --- | --- | --- | --- | --- |
| start_to_bar_ms | 146.4 | 157.7 | 106.6 | 119.2 | 0.74 |
| start_to_first_menu_ms | 157.0 | 171.0 | 116.7 | 135.8 | 0.77 |
| switch_ms median (native, dbusmenu, added) | 43.5, 43.6, 45.3 | 44.1, 44.1, 45.9 | 7.5, 6.7, 6.9 | 8.1, 6.9, 6.3 | 0.18, 0.16, 0.15 |
| idle_wakeups_60s | 346 | 358 | 127 | 120 | 0.35 |
| idle_cpu_ticks_60s | 5 | 4 | 3 | 2 | 0.56 |
| storm_cpu_ticks (30 s) | 370 | 347 | 267 | 249 | 0.72 |
| storm_wakeups | 50370 | 50322 | 36090 | 36278 | 0.72 |
| rss_kb_start | 59000 | 59196 | 64408 | 64672 | 1.09 |
| rss_kb_after_storm (10 min) | 59160 | 59344 | 64440 | 64688 | 1.09 |

The first menu now follows the bar by 10 to 17 ms (old 11 to 13). Idle
CPU is below the old Menu's since S14 stopped the refreshes of hidden
status items. Memory is still higher (all twelve status item bundles are
loaded, as the old Menu loads every extra).

### The perf script fix

The first round (same binaries, same day) measured MenuNext with every
status item shown and the old Menu with only the bell: `perf-run.sh`
restarts Menu five times for the start numbers, without the
`-GSMenuExtraEnabled '()'` that `session.sh` passes. The old Menu keeps
the list it saved at the session's first start (QUIRKS S33), MenuNext
applies a command line list to that run only, so it came back with its
default items (CPU, RAM, WLAN, sound, clock and the rest). The start loop
now passes the same setting as `session.sh` (none unless `AB_EXTRAS=1`).
For reference, the first round's ratios with that mismatch:
start_to_bar 0.43, start_to_first_menu 0.75, switch medians 0.13 to 0.15,
idle_wakeups 1.23, idle_cpu_ticks 4.00 (14 and 14 ticks against 3 and 4),
storm_cpu_ticks 0.95, rss 1.06 to 1.07.

## Memory

Measured 8 s after start in one `Tests/AB/session.sh` session on :245
(status items off), both Menus started one after the other with
`/proc/PID/smaps` read at the same moment of their life, two runs each.
To test the Clock alone, the same binary ran against a System/Library
of symbolic links that differed only in `Clock.bundle`
(`GNUSTEP_CONFIG_FILE`). Callers into ICU were found with gdb
breakpoints on its entry points.

Resident KB by mapping, run 1 (the second run is within 130 KB):

| Mapping | Old | MenuNext before | MenuNext after | Why |
| --- | --- | --- | --- | --- |
| libicudata | 588 | 2108 | 588 | the Clock's `NSDateFormatter` at load (calendar and date data) |
| libicui18n | 1588 | 2524 | 1588 | the same |
| libicuuc | 1564 | 1752 | 1564 | the same |
| [heap] | 15824 | 16036 | 14736 | about 1 MB of freed start allocations, now trimmed |
| thread arenas (anonymous) | 456 | about 2200 | 1324 | the names thread's arena (1328, of it 400 live) and one other thread's |
| other anonymous, stacks | 2536 | about 2500 | 2508 | equal |
| executable | 1416 | 1096 | 1092 | |
| libgnustep-base | 5180 | 5328 | 5328 | |
| status item bundles | 672 | 784 | 784 | all twelve are loaded by both Menus |
| VmRSS | 58108 | 62788 | 58000 | |

Threads: the old Menu 8, MenuNext 6.

- The Clock made its two date formatters in `-init`, and GNUstep's
  `NSMenu` calls `menuNeedsUpdate:` while items are added, which
  formatted the date at load as well. The old Clock extra makes its
  formatters in `menuExtraDidLoad`, which only an enabled extra gets.
  The formatters are now made when the menu first opens (`menuWillOpen:`,
  which the status items host sends before the menu is shown):
  62788 and 62824 KB went to 59860 and 59736.
- glibc gives memory back only from the top of a heap. The old Menu
  calls `malloc_trim` after it reads its icons. In MenuNext,
  `malloc_trim(0)` through gdb gave back 2.0 MB (the old Menu's gave back
  24 KB). MenuNext now trims once, 3 s after start
  (`MBLifecycleReleaseFreedMemory`, glibc only): 59860 and 59736 KB went
  to 58000 and 58100 (without the Clock fix: 62788 and 62824 to 61024
  and 61132). Still 61036 and 61052 at 30 s, so nothing grows back.
- Arenas: `MALLOC_ARENA_MAX=1` alone saved 1.2 MB, but on top of the trim
  only about 100 KB 8 s after start, so at first there was no `mallopt`,
  and the names stay on their thread (R1). What is left in the arenas is
  live data (the names table) that the old Menu keeps in its main heap.
  MenuNext's heap plus arenas (16060 KB) is now below the old Menu's
  (16280). V2's perf runs found five arenas after the switches, so since
  86d2d7c1 `main` limits glibc to two (`MBLifecycleLimitArenas`).
- Status item bundles: both Menus load all twelve, and they make up
  less than 0.8 MB in each. They were never the difference.

Left: nothing worth chasing. MenuNext is within 0.1 MB of the old Menu
(below it in both runs). The old Menu measured here was the one installed
on 2026-12-16. The `Tests/Perf/perf.sh` numbers above predate both fixes;
V2 below measured them with the fixed Clock bundle installed.

After the switches (2026-12-17, `rewrite` at 86d2d7c1, two arenas):
`perf.sh`'s `rss_kb_start` was 59228 KB against the old Menu's 58616,
although both were level 8 s after start, so the 0.6 MB came with the
work. `perf.sh` runs with a 10 s storm, `/proc/PID/smaps` 30 s into the
idle minute and then `call malloc_trim(0)` through gdb: MenuNext went
from 59228 to 58512 KB (540 KB from the second arena, which the worker
threads share, 176 KB from the main heap), the old Menu from 58604 to
58544. So it was freed memory again, left by the focus reports, menu
reads and replies of the 600 switches after the one trim 3 s after
start. MenuNext now gives freed memory back whenever the bar has been
quiet for 3 s after activity (the start, a focus report, menus shown;
`MBQuietMemoryRelease` in `Sources/System/MBLifecycle.m`, used in
`Sources/main.m`; ARCHITECTURE "Freed memory release"). One one-shot
timer at a time: during a storm it fires at most every 3 s, a quiet bar
has none. In `perf.sh` the trim comes 2.9 s before the idle minute
(strace), and a `malloc_trim(0)` at its end gives back only 20 to 40 KB.
Four short runs then read 58192 to 58432 KB 57 s into the idle minute
(the old Menu 58488 and 58656). Four full runs, alternating:

| Run | rss_kb_start old / new | rss_kb_after_storm old / new | idle_wakeups_60s old / new | idle_cpu_ticks_60s old / new |
| --- | --- | --- | --- | --- |
| 1 | 58504 / 58868 | 58656 / 58808 | 356 / 126 | 4 / 2 |
| 2 | 58592 / 58404 | 58752 / 58376 | 348 / 126 | 3 / 2 |
| 3 | 58384 / 58324 | 58536 / 58264 | 353 / 126 | 5 / 2 |
| 4 | 58620 / 58256 | 58804 / 58208 | 349 / 127 | 4 / 2 |

Before: 58616 / 59228 and 58780 / 59228 (one run of each). MenuNext is
now below the old Menu in three of four runs and 0.36 MB above it in
run 1 (mean 58463 against 58525 KB before the storm, 58414 against
58687 after it). Run 1's extra could not be traced (no smaps were taken
in that run; runs 3 and 4 took them and were below). Idle and storm
numbers did not get worse: a full run of the 86d2d7c1 build right after
these (without the change) had 128 idle wakeups, 2 idle ticks, 258
storm ticks and 37002 storm wakeups (new: 126 to 127, 2, 241 to 275,
36648 to 36985); its `rss_kb_start` and `rss_kb_after_storm` were both
58928.

## V2 (final)

The last check before the switch: both A/B tiers with status items off
and on, reruns of every difference, and two `Tests/Perf/perf.sh` runs per
Menu, of the tree after R1, S14, the memory fixes and dev's fixes of
QUIRKS S15 to S44 in the old Menu.

### What was run

- Tree: `rewrite` at 9987d146 (dev merged at 2487ea39, so `Menu/` is
  current dev with S15, S17, S20 to S32, S40, S41, S43 and S44 fixed),
  copied with `git checkout-index` and built in the Debian chroot with
  `-j4`, zero warnings. Installed to SYSTEM: libStatusBar and
  libBacklightBackend (`Libraries/`), the old Menu
  (`/System/Library/CoreServices/Applications/Menu.app`), MenuNext and its
  twelve status item bundles (`/System/Library/StatusItems`, the Clock
  with its formatters made on first open). MenuNext links the installed
  libStatusBar.so.1 and libBacklightBackend.so.1. Nothing new in /Local.
- `ab.sh compare` of `Menu.app/Menu` against `MenuNext.app/MenuNext`, one
  compare per scenario, status items off on display :260 and
  `AB_EXTRAS=1` on :262 at the same time (each in a session of its own,
  as in V1): 37 stand-in scenarios and 14 real-program scenes (every
  program installed), so 102 compares. Then every scenario with a
  difference that is not a known label or grab width was run three more
  times on both sides (status-items off, nomenu-quit-unanswered on, and
  chromium-again, desktop, gedit, gimp and terminal-windowless off and on).
- `Tests/Perf/perf.sh` on :264, old, new, old, new, with nothing else
  running (no build, no A/B session). `/proc/PID/smaps` of both Menus was
  read 30 s into the idle minute of the second runs.
- The container restarted once just before the first compare, so the
  first compares ran with a cold file cache. `ab.sh compare` runs the old
  Menu first, so the old side paid for loading the programs: in the first
  real-tier compares the old side's steps came 6 to 20 s later than the
  new side's (Chromium 22 s against 1.8 s at its first step); in the
  reruns both sides were within a second. Three of the first differences
  below are of that.

### Results, stand-in tier

`AB_EXTRAS` unset: `87 steps same, 2 same but explained, 0 unexplained`,
one failure (status-items, flaky, below). `AB_EXTRAS=1`: `6 same, 82 same
but explained (grab widths), 1 unexplained` (nomenu-quit-unanswered start,
flaky, below), no failure. Every other `expect` held on both sides.

| Scenario | Status items off | Status items on | Result |
| --- | --- | --- | --- |
| bar-geometry | same (expects only) | same | same |
| dbusmenu-children, -default, -focus-juggle, -focus-juggle-early, -layout-update, -no-quit, -no-quit-key, -props-only, -quit-key | same | grab width | same |
| dbusmenu-late-export-3000 | same; menus 21 ms after the export (old 100) | same; 26 ms (old 94) | same |
| dbusmenu-late-export-600 | same; 31 ms (old 75) | same; 38 ms (old 15) | same (both poll, 0.05 s new, 0.1 s old; R1 saw new no later in 4 of 5) |
| gs-change-menu | after: S45 labels | the same; grab width | same (label) |
| gs-crash | same; bar back 49 ms after the program ended (old 1185) | same; 43 ms (old 1188) | intended (S04) |
| gs-default, gs-file-first, gs-info-submenu, gs-menu-keyboard, gs-no-quit, gs-quit-key, gs-shortcut, gs-slow-menu, gs-two-windows, gs-windowless | same | grab width | same |
| gs-search-action | same; old XPASS on every expect | the same | same: S25 is fixed in the old Menu (c137b8c6), the scenario's `bug S25` mark is stale |
| nomenu-class, -default, -desktop-entry, -dialog, -entry-removed, -generic-class, -helper-windows, -quit-key | same | grab width | same |
| nomenu-quit-unanswered | same | start: old grab all black (29334 px), 1 of 4 runs | flaky, old side |
| search-launch | same; new `--from-entry`, old the PATH command | the same | intended (Q325, Q326) |
| status-items | FAIL "a click on the clock opens its menu" (new), 1 of 4 runs | same; grab width, 4 of 4 | flaky, new side (below) |
| takeover | same | grab width | same |

### Results, real-program tier

`AB_EXTRAS` unset: `40 same, 0 explained, 4 unexplained`. `AB_EXTRAS=1`:
`3 same, 37 explained, 4 unexplained`. Four runs of each scene that
differed (the first and three reruns), off and on.

| Scene | Status items off | Status items on | Result |
| --- | --- | --- | --- |
| chromium | same | grab width | same |
| chromium-again | first: Chromium's own Stop enabled and View source disabled on the old side (page still loading, cold run, 1 of 1); old labels the system and Chromium menus `dbusmenu` (2 of 3 reruns) | first: the same Chromium state (cold run); reruns same | same (label); Chromium's state in the cold runs |
| desktop | terminal: old `applicationMenus` without a window (cold run, Terminal 7.9 s late); 3 reruns same | same, 4 of 4 | flaky, old side, 1 of 8, cold cache |
| featherpad | same | grab width | same |
| gedit | other: old showed gedit's added menu with xterm recorded in front (cold run); 3 reruns same | the same in the cold run; 3 reruns same | flaky, old side, 2 of 8 (both cold runs; V1 1 of 5) |
| gimp | shown: same in the first run, light band in 1 of 3 reruns | band in 3 of 4 | flaky, both sides (the GIMP window at the bar's edge, as V1) |
| gimp-dialog | same | grab width | same |
| menu-restart | old lost GIMP's Black Point Compensation mark; after step 24.8 s against 11.5 s | the same (26.1 s against 11.3 s) | intended (S18) |
| quit-menuless | same | grab width | same |
| switch-storm | same | grab width | same |
| terminal | same | grab width | same |
| terminal-new-window | same | grab width | same |
| terminal-windowless | windowless: label, 4 of 4; terminal: Terminal's window title `pts/1` against `pts/0`, 1 of 4 | windowless: label, 4 of 4; old bar tinted bluish over its whole width, 1 of 4 | same (label); the old Menu did not hang (S44 fixed on dev) |
| xterm | same | grab width | same |

### Summary

| | Stand-in tier (37) | Real tier (14) | All (51) |
| --- | --- | --- | --- |
| same | 33 | 10 | 43 |
| intended | 2 | 1 | 3 |
| regression | 0 | 0 | 0 |
| flaky | 2 | 3 | 5 |
| cannot run here | 0 | 0 | 0 |

"same" includes the label and grab width rows. Against V1: gs-search-action
moved from intended to same (the old Menu now has the S25 fix), the late
export regressions are gone, terminal-windowless no longer hangs the old
Menu.

### The differences, one by one

- **status-items, clock click (new, 1 of 4 runs off, 0 of 4 on).** After
  the click on the clock the number of visible windows of class Menu did
  not rise above the count before the click within 5 s, and the same
  happened at the second click on the keyboard item. Every later step that
  needs those menus open held in the same run: Left opened 8 of 8 item
  menus, Escape closed them, and the keyboard item's menu switched the
  layout to DE through Down, Down, Return after the second click. So the
  menus opened; what failed is the window count within 5 s
  (`Tests/AB/scenarios/status-items.sh` 179 to 189: `wait_for 5
  menu_windows_are 1`, then `before=$(menu_windows)`, the click, `wait_for
  5 more_menu_windows "$before"`). The cause was not found: the run left
  no trace of it (no timeout of the first wait, nothing in Menu's log),
  and it did not come back in three reruns. Candidates: `before` read
  while another window of class Menu (the notification panel closed just
  before, line 175) was still mapped, so the open menu did not raise the
  count above it; or the click came while the items still slid into place
  after the pane ticked the CPU item again (Q386, line 134) and the menu
  opened late. Next step (not done): note `before` and the window list at
  each wait in the scenario, and run status-items off ten times. Nothing
  points at MenuNext's menus themselves.
- **nomenu-quit-unanswered start (old, 1 of 4, status items on).** The old
  Menu's first grab was black over the whole common width: the bar was
  mapped but not yet drawn when `record start` grabbed. Later steps were
  the same. Old side only; no fix needed in MenuNext.
- **desktop, gedit, chromium-again in the cold run (old).** The old Menu
  ran first with an empty file cache; Terminal, gedit and Chromium came up
  6 to 20 s late and the scenes recorded a moment of the programs' own
  start: Terminal without a key window (desktop), gedit taking the focus
  after xterm (gedit, the same race as V1's 1 of 5), Chromium still loading
  its page (Stop enabled). None came back in the reruns.
- **Old inspector labels (chromium-again first, terminal-windowless
  windowless).** The old inspector names the system menu, and in Chromium
  the application menu Menu adds, after the program's source
  (`dbusmenu`, `gnustep`) in some runs; MenuNext says `menu` for both, as
  the old inspector does in the other runs. Cause in the old Menu:
  `AppMenuWidget` inserts the system menu and the Quit menu into the menu
  object the protocol handler returned (`Menu/AppMenuWidget.m` 1405 and
  1418); when the handler hands back the same object again,
  `MenuInspectorNoteSource` labels every item in it, the inserted ones
  included (`Menu/MenuProtocolManager.m` 259 for a cached D-Bus window,
  380 for `getApplicationMenuForPID:`, the windowless case). The labels
  are not drawn. Fix (old Menu, not applied): note `menu` for the two
  inserted items right after inserting them, or skip items that already
  carry a source in `MenuInspectorNoteSource`; until then a
  `label_bug S45 windowless` mark in `real/terminal-windowless.sh` would
  make the compare report it as explained.
- **terminal-windowless, old bar tinted (1 of 4, status items on).** In the
  windowless step, right after Command-Space search started Terminal, the
  old bar's grab was bluish over its whole width (211,218,221 against
  204,206,208 at the left); the old side's earlier steps and MenuNext's are
  the same color. Probably the old search box, which since 33e249e5 keeps
  its non-opaque dock window between showings, still mapped over the bar
  at the grab (`record` waits only for other programs' windows). Old side
  only.
- **terminal-windowless terminal step (1 of 4).** Terminal named its
  window after `pts/1` on the old side and `pts/0` on the new: a pseudo
  terminal left by the session before. Not Menu.

### Performance

`Tests/Perf/perf.sh`, two full runs each, alternating, every run complete
with no notes. Old: `Menu.app/Menu` of 9987d146, new: `MenuNext` of
9987d146. Status items off on both sides.

| Number | Old 1 | Old 2 | New 1 | New 2 | V2 new/old | R1 new/old | V1 new/old |
| --- | --- | --- | --- | --- | --- | --- | --- |
| start_to_bar_ms | 139.7 | 139.7 | 106.4 | 83.3 | 0.68 | 0.74 | 0.65 |
| start_to_first_menu_ms | 148.9 | 146.6 | 119.8 | 94.3 | 0.72 | 0.77 | 1.06 |
| switch_ms native median / p95 | 42.0 / 44.9 | 41.9 / 45.1 | 7.4 / 9.9 | 6.2 / 8.2 | 0.16 / 0.20 | 0.18 / - | 0.16 / 0.21 |
| switch_ms dbusmenu median / p95 | 41.2 / 45.4 | 42.2 / 45.5 | 5.9 / 7.5 | 5.6 / 7.5 | 0.14 / 0.17 | 0.16 / - | 0.13 / 0.15 |
| switch_ms added median / p95 | 42.6 / 45.9 | 42.9 / 46.6 | 5.5 / 7.5 | 5.7 / 7.6 | 0.13 / 0.16 | 0.15 / - | 0.13 / 0.15 |
| switch_ms missed (each kind) | 0 | 0 | 0 | 0 | - | - | - |
| dbus_messages_per_switch | 0.21 | 0.21 | 0 | 0 | 0.00 | - | 0.00 |
| idle_wakeups_60s | 352 | 345 | 120 | 121 | 0.35 | 0.35 | 0.61 |
| idle_cpu_ticks_60s | 4 | 4 | 1 | 2 | 0.38 | 0.56 | 1.88 |
| idle_involuntary_60s | 0 | 2 | 0 | 0 | - | - | - |
| storm_cpu_ticks (30 s) | 305 | 270 | 241 | 243 | 0.84 | 0.72 | 0.79 |
| storm_wakeups | 49628 | 49919 | 36652 | 36660 | 0.74 | 0.72 | 0.72 |
| rss_kb_start | 58312 | 58564 | 59640 | 59820 | 1.02 | 1.09 | 1.06 |
| rss_kb_after_storm (10 min) | 58492 | 58732 | 59688 | 59844 | 1.02 | 1.09 | 1.07 |

`missed_wm` (native/dbusmenu/added): old 4/0/2 and 6/0/6, new 0/0/1 and
2/2/0. Neither Menu grows under the storm (old +180 KB, new +48 and
+24 KB in ten minutes).

Every number but memory is better than the old Menu's, most by far: the
bar is up a third sooner, the first menu follows 13 and 11 ms after the
bar (old 9 and 7), a switch takes a sixth of the time and sends no D-Bus
message, idle costs a third of the wakeups and fewer ticks. Memory went
from +5.4 MB (R1) to +1.3 MB (2 %), but is still above the old Menu.

Resident KB by mapping in the idle minute of the second runs (after the
five starts and the 600 switches, 8 stand-ins open):

| Mapping | Old | New | New - old |
| --- | --- | --- | --- |
| thread arenas and other anonymous | 3084 | 5076 | +1992 |
| [heap] | 16592 | 15568 | -1024 |
| executable | 1436 | 1088 | -348 |
| libgnustep-base | 5036 | 5164 | +128 |
| libStatusBar, libBacklightBackend | 0 | 80 | +80 |
| VmRSS | 58564 | 59820 | +1256 |

The difference is the malloc arenas of MenuNext's threads: five arena
heaps with 732, 412, 384, 336 and 444 KB resident (2.3 MB), against two
of 132 and 208 KB in the old Menu. Right after start (Memory, above) the
arenas held 1.3 MB; the switches add about 1 MB more, while the main heap
stays 1 MB below the old Menu's. MenuNext trims once, 3 s after start
(`Sources/System/MBLifecycle.m` 161), before the worker threads (X,
Distributed Objects, D-Bus, names) have done their share of the work.

### Regressions

| What | Cause | Proposed fix (not applied) |
| --- | --- | --- |
| (perf) `rss_kb_start` and `rss_kb_after_storm` 1.02 (+1.3 MB, +1.1 MB) | Fixed (see Memory, "After the switches"). The worker threads' arenas: limited to two since 86d2d7c1 (1.01, +0.6 MB left, freed memory of the switches), and since then freed memory is given back after 3 s of quiet after activity, not only once after start. Four alternating runs: mean `rss_kb_start` 58463 against 58525 KB, `rss_kb_after_storm` 58414 against 58687 (0.999 and 0.995; below the old Menu in three of four runs). | `Sources/main.m`, `Sources/System/MBLifecycle.m` |

No A/B scenario of either tier differs by a regression.

### Verdict

MenuNext is functionally equivalent to the old Menu. In 102 compares and
36 reruns no step differs by something MenuNext does wrong: every
remaining difference is intended (S04, S18, Q325/Q326), a label of the
old inspector, the grab width, a flaky moment of a program or the
harness, or the old Menu's own start in a cold cache. Every `expect` held
on the new side except one count in status-items that the same run's
later steps contradict. For PLAN "Phase 7: switch", the A/B condition is
met (each difference listed here); the perf condition misses only on
memory, 1.3 MB (2 %) above the old Menu, with the cause and a one-line fix
above.

## Harness notes

- `menu-inspect grab` with status items on could not compare the two
  Menus (the width rule above). Since R1 grabs are compared on their
  common width, which makes `AB_EXTRAS=1` usable.
- The `source` label differences made every D-Bus and toolkit module
  scenario "differ unexplained" against this old Menu. Since R1 MenuNext
  labels the menu Menu builds for Quit as the old Menu does, and the
  stand-in tier with status items off exits 0.
- The late export scenarios note the milliseconds from the program's
  export to its menus on the bar (`menus_after_export`), since step times
  are rounded to the 0.2 s polling and cannot tell the Menus apart.
- A Menu that hangs holds up `ab.sh compare`: the watchdog sends TERM to
  the scenario shell, but the shell waits for its `menu-inspect` child,
  which did not give up after its 10 s. The run went on once that
  `menu-inspect` was stopped by hand.

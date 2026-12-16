# Task cards for the Menu rewrite

See `AGENT_BRIEF.md` for the rules and `PLAN.md` for the phases. Status:
open, running, review, done.

## Phase 0

### R0.2 Quirk inventory, first pass (four cards, run in parallel)

Common to the four cards:

Goal: list every special case the old Menu handles in your group, one row
each, so the rewrite can be tested against all of them.

Produce: `rewrite/Menu/inventory/<group>.md` with one table:

```
| Id | Symptom (what a user sees without it) | Trigger (program, toolkit, sequence) | Old code (file:line) | Cause (if known) | Test today |
```

- Id: `<group letter><number>`, for example `A01`. The lead renumbers when
  merging into QUIRKS.md.
- Symptom: plain words, from the user's side ("the bar flickers to empty
  when switching to Chromium").
- Trigger: the program or toolkit and the sequence of events, as precise as
  the code or the commit says.
- Old code: every place that handles it, as `path:line` relative to `Menu/`.
- Cause: what the comment or commit says is behind it; "unknown" if
  nothing says.
- Test today: the unit test (`Tests/Unit/t_*.m`, with the set name) or
  uitest (`Tests/*.uitest`) that covers it, or "none". Check by reading the
  tests, do not guess.

What counts as a row: a workaround, retry, grace period, timer with a
special purpose, filter, cache rule, program-specific branch, race guard,
error trap, or a policy that changes what the user sees (adding Quit,
renaming menus). Ordinary features are not rows unless they contain such a
case. Also list, in a second table, every timer you find (`NSTimer`,
`performSelector:afterDelay:`, `dispatch_after`, run loop timers):
`| file:line | period | why it exists |`.

How to find them: read every file of your group fully, not only grep
hits. Search terms that help: workaround, quirk, hack, race, retry, grace,
late, early, never, transient, stale, BadWindow, XSetErrorHandler,
afterDelay, and program names (Chromium, Chrome, Firefox, Electron, GIMP,
LibreOffice, Qt, GTK, Java, Wine, xterm, Terminal, Steam).

Done when: every file of the group is read and listed at the top of your
file as "read: <file> (<lines> lines)"; each row has all columns filled.

Do not: change any source file; build anything.

#### R0.2-A Bar, focus and windows (group A)
Files in `Menu/`: AppMenuWidget.*, MenuController.*, MenuApplication.*,
MenuApplicationActivation.*, MenuBarStateMachine.*, MenuBarView.*,
MenuBarGeometry.*, MenuBarLayout.*, CustomMenuPanel.*, RoundedCornersView.*,
WindowMonitor.*, WindowSwitchContext.*, MenuUtils.*, MenuFocusReturn.*,
MenuTransientOwner.*, MenuWindowMemory.*, MenuWindowWatchdog.*,
MenuXErrorTrap.*, PrimaryMonitor.*, MenuRunLoopModes.h, GSWeakTimer.*,
main.m.

#### R0.2-B Menu sources (group B)
Files in `Menu/`: DBusConnection.*, DBusMenu*.*, DBusSubmenuManager.*,
GTK*.*, GNUStepMenu*.*, GNUStepMenuIPC.h, MenuProtocolManager.*,
MenuCacheManager.*, MenuPushGate.*, MenuContentsMatch.*, MenuInfoSubmenu.*,
MenuDBusWakeups.*, MenuItemSubmenuSwizzle.m, and `ToolkitModules/`
(core, gtk, gtk4, qt, README.md).

#### R0.2-C Quit, system, shortcuts, search and the rest (group C)
Files in `Menu/`: MenuQuit*.*, ForceQuitPanel.*, SystemActions.*,
X11ShortcutManager.*, MenuShortcutItems.*, MenuPowerKey.*,
MediaKeyController.*, MPRISMediaController.*, MediaHub.*, ActionSearch*.*,
AboutComputer*.*, MenuInstanceTakeover.*, CrashHandler.*,
ProcessHogMonitor.*, MenuExtraManager.*, GSMenuExtra*.*, GSExtrasMenuView.*,
MenuExtrasPrefPanel.*, MenuItemsFolder.*, TintedMenuItemCell.*,
MenuTrackingKeyboard.*, MenuCloseKey.*, MenuDesktopEntryNames.*,
RunningApplicationList.*, MenuProfiler.*, *BacklightBackend.*.
The bundles in `MenuExtras/` are not part of this card.

#### R0.2-D History and documents (group D)
Read: `git log --format='%h %s%n%b' -- Menu` (every commit), and
`Menu/ARCHITECTURE_REVIEW.md`, `ARCHITECTURE_PROPOSED.md`, `OPTIMIZATION.md`,
`CACHING.md`, `PROFILING.md`, `PROTOCOL.md`, `README.md`.
Rows: every commit whose title or body describes behavior that now works,
or a problem that no longer happens, in the bar, focus, menus, sources,
quit, search or shortcuts (skip MenuExtras-only commits, build-only commits
and pure refactors; list the skipped commits by hash in one line each at
the end, with the reason). For each row the "Old code" column names the
files the commit changed. The "Test today" column names the test the commit
added, if any.

### R0.3 Inspector (lead)
### R0.4 Stand-in programs (two cards, run in parallel)

Common to both cards:

Goal: small programs that behave like the real programs of QUIRKS.md, each
quirk behind a command line switch, so the A/B suite can reproduce every
case without the real programs, in CI.

Where: `rewrite/Menu/Tests/Clients/`, one `GNUmakefile` there that builds
every stand-in (GNUstep makefiles: `tool.make` for C/ObjC tools,
`application.make` for the GNUstep program). Only libraries every
supported system has: GNUstep base and gui, libX11, libdbus-1. No Python,
no GTK, no Qt, nothing new.

How to check each switch: in a private session of your own,
`sh rewrite/Menu/Tests/AB/session.sh start N` (N given in your card; it
runs the installed Menu with its inspector), then `. /tmp/ab-session/N/env.sh`,
start the stand-in, activate its window with `xdotool windowactivate`,
and read `rewrite/Menu/Tests/AB/obj/menu-inspect snapshot` and
`menu-inspect events`. Stop with `session.sh stop N`. Build
`rewrite/Menu/Tests/AB` once first (`gmake` there). Work in the chroot copy
`/gershwin/tmp/wa/gc` and copy your files back to the repository.

Produce, besides the programs: `rewrite/Menu/Tests/Clients/README.md`
(each stand-in, each switch, and the QUIRKS behavior it reproduces) and
`rewrite/Menu/Tests/Clients/check-<name>.sh` that starts a session, runs
every switch and checks what the inspector reports (exit 0 when all
checks hold, a line per check). These scripts become the first A/B
scenarios.

Done when: zero warnings; `check-<name>.sh` passes against the installed
Menu three times in a row; the README lists every switch.

Do not: change `Menu/` (report what you would change instead); use display
:274 or any display not given in your card; stop processes you did not
start.

#### R0.4-1 gs-client and nomenu-client (display 241)
- `gs-client`: a GNUstep program (it exports its menu through the theme
  like every GNUstep program). Switches (user defaults, so
  `-switch YES` on the command line): `-windowless YES` (closes its last
  window at start and stays running: Menu shows its application menus);
  `-infoSubmenu YES` (an Info submenu with About in the application menu,
  which Menu flattens to "About <Name>"); `-noQuit YES` (no Quit item:
  Menu adds one); `-fileFirst YES` (Quit in a first menu named File, as
  GIMP does: Menu moves it to an added application menu);
  `-changeMenuAfter SECONDS` (renames an item and disables another after
  that time: Menu must show the change); `-twoWindows YES` (two windows of
  one program); `-slowMenuMs N` (blocks the main loop N ms when Menu asks
  for the menu). Read GNUStepMenuImporter.m, MenuInfoSubmenu.m and
  MenuQuitPolicy.m to know what Menu does with each.
- `nomenu-client`: a plain X11 program in C. Switches: `--class NAME`
  (WM_CLASS), `--title TEXT`, `--desktop-entry` (writes a desktop entry
  with Name= into the session's XDG data dir so Menu finds the name there),
  `--no-desktop-entry` (Menu must fall back to the window properties or
  the executable name), `--dialog` (a transient dialog window),
  `--helper-windows N` (unmapped and override-redirect helper windows, as
  Chromium makes). Read MenuDesktopEntryNames.m, MenuUtils.m and
  MenuQuitPolicy.m.

#### R0.4-2 dbusmenu-client (display 242)
- `dbusmenu-client`: a C program with libdbus and Xlib that shows one X
  window and exports its menu over D-Bus the way Chromium, Firefox and
  Electron programs do: `com.canonical.dbusmenu` on an object path, and
  `RegisterWindow` on the `com.canonical.AppMenu.Registrar` that Menu owns
  (and/or the X properties Menu reads; read DBusMenuImporter.m,
  DBusMenuParser.m, DBusMenuLayout.m and DBusSubmenuManager.m to see
  exactly what Menu expects and accepts). Answers GetLayout,
  GetGroupProperties, Event (prints the activated item id to stdout, so a
  check can see a click arrived) and AboutToShow. Switches:
  `--late-export MS` (sets the X properties / registers, then exports the
  interface only MS later), `--children-on-about-to-show` (submenus are
  empty until AboutToShow, as Electron does), `--layout-update-after S`
  (changes a label and emits LayoutUpdated), `--props-only` (only the X
  properties, no RegisterWindow), `--focus-juggle` (on activation briefly
  focuses a helper window and back, so _NET_ACTIVE_WINDOW passes 0 or
  another window), `--no-quit` (menu without Quit). Use a session bus
  name of its own per process.
### R0.5 A/B runner (two cards, one after the other)

#### R0.5-1 The runner and the stand-in scenarios (display 243)

Goal: `rewrite/Menu/Tests/AB/ab.sh`, which runs scenarios against a Menu
binary and compares two binaries, as PLAN.md R0.5 describes. Until the
rewrite exists both sides are the old Menu, so `compare` old against old
must report no difference (that is the check of this card).

Read first: PLAN.md sections R0.5 and "A/B setup"; `Tests/AB/session.sh`
(the private session; use it, do not write another);
`Tests/AB/menu-inspect.m` (the inspector client);
`Tests/Clients/README.md` and the three `check-*.sh` there (the stand-ins
and what they show today); QUIRKS.md section 18 (S02 to S05 are
recorded by the stand-ins).

Build:
1. `menu-inspect` gets three commands, so no script needs Python, jq,
   ffmpeg or ImageMagick (none is promised on CI systems):
   - `menu-inspect tree`: the shown state and menu tree only, in a stable
     form for comparing: keys sorted, without times, window ids, pids and
     the status items (their titles change by themselves: clock, CPU).
   - `menu-inspect grab FILE`: the bar's own part of the screen, from the
     left edge to where the status items start (bar frame minus the
     widths the inspector reports), read with XGetImage and written as a
     binary PPM. Device scale 1.
   - `menu-inspect same A B`: exit 0 when two `tree` files or two PPM
     files are equal; prints the first difference otherwise.
2. `Tests/AB/lib.sh`, sourced by scenarios after the session is up:
   `client NAME ARGS...` (start a stand-in from Tests/Clients, remember
   its pid, stop it at the end), `activate PID` (activate the program's
   own window, as the check scripts' `window_of` finds it), `settle`
   (wait until the inspector's event index stops moving for 300 ms, at
   most 10 s), `record STEP` (write `STEP.tree`, `STEP.ppm` and the time
   since the scenario started into the scenario's result directory),
   `note TEXT` (a line in the result). Scenarios do nothing else with the
   display directly except through `xdotool`.
3. `Tests/AB/scenarios/<name>.sh`: one per case the check scripts cover
   now (gs-client, nomenu-client and dbusmenu-client switches), each a
   few lines using lib.sh, each with a comment naming the QUIRKS rows it
   covers.
4. `ab.sh run BINARY OUTDIR [scenario...]`: one session per scenario
   (`MENU_BINARY=BINARY session.sh start 243`, the scenario, `stop`), so
   no scenario sees state of the one before (QUIRKS S02 shows why).
   `ab.sh compare BIN_A BIN_B [scenario...]` runs both into a scratch
   directory and prints one line per scenario and step: `same`,
   `tree differs: ...` or `pixels differ: ...`, plus the time of each
   step on both sides; exit 0 only when everything is the same.
   Timings are reported, never compared, in this card.
5. `Tests/AB/README.md`: how to run it, how to write a scenario.

Done when: zero warnings; `ab.sh compare` with the installed Menu on both
sides reports `same` for every scenario in three runs in a row (a
scenario that is not stable is a finding: report it, mark it in the
README, and make its record wait for the right condition rather than
sleep longer); every scenario names its QUIRKS rows.

Do not: change `Menu/`; use display :274 or any display but 243; stop
processes you did not start; add a dependency (Python, jq, ffmpeg,
ImageMagick); commit.

#### R0.5-2 The scenes of the bar harness (display 243)

Goal: the 14 scenes of the old bar harness as scenarios of the
real-program tier of `Tests/AB`, so `ab.sh compare` checks real programs
the same way it checks the stand-ins.

Read first: `Tests/AB/README.md`, `ab.sh`, `lib.sh` and two scenarios
(the runner, R0.5-1); `/gershwin/tmp/wa/harness.sh` (the old harness: what
each scene does and the environment the programs need: `GTK_PATH`,
`GTK_MODULES`, `GIO_EXTRA_MODULES`, `QT_PLUGIN_PATH`,
`QT_QPA_PLATFORMTHEME` for the toolkit modules); QUIRKS.md sections on
focus, helper windows, dialogs, Quit of menuless programs, desktop,
windowless programs and Menu restart.

Build:
1. `Tests/AB/real/<name>.sh`, one per scene: gimp, terminal (and its
   application menu opened), gedit-early (recorded 0.3 s after
   activation) and gedit, xterm (and its added menu opened), featherpad,
   chromium (and its first menu opened), gimp-dialog, switch-storm (eight
   rounds over six programs, 70 ms apart, the bar must end on the last
   one), menu-restart (Menu stopped and started again in the session,
   then GIMP's menus come back), quit-menuless (xlogo, Command-Q from
   the added menu quits it), desktop (a click on the empty desktop),
   terminal-windowless (Terminal's last window closed, Terminal chosen in
   Command-Space search: its menus show without a window),
   terminal-new-window (Command-N, the new window has the menus),
   chromium-again. Each scene needs only the programs it uses, starts
   them in its own session, and records with `record`. A scene whose
   program is missing records `skipped: PROGRAM not installed` and
   passes.
2. lib.sh gains what the scenes need, in the style of what is there:
   `program NAME ARGS...` (a real program, started with the toolkit
   module environment, stopped at the end like `client`), `window_by_class
   CLASS [TITLE]` (its normal, non-dialog window), `open_menu INDEX`
   (clicks the INDEX-th title of the bar by the inspector's positions,
   records, presses Escape). Opened menus are recorded as trees, not
   pixels.
3. `ab.sh` runs the real tier with `ab.sh run --real ...` and
   `ab.sh compare --real ...`; without `--real` only the stand-ins run,
   as today (CI runs those).
4. README: the real tier, which programs each scene needs.

Done when: zero warnings; `ab.sh compare --real` with the installed Menu
on both sides is clean in three runs in a row; each scene names its
QUIRKS rows; a scene with a missing program is skipped, not failed.

Do not: change `Menu/`; use any display but 243; stop processes you did
not start; add a dependency; commit.

### R0.6 Protocol usage of real programs (display 243, after R0.5-2)

Goal: a measured table of which importer of the old Menu serves each real
program, so the rewrite keeps only the sources that serve something.

Read first: PLAN.md R0.6; `Menu/MenuProtocolManager.m` and the importers
(`GNUStepMenuImporter`, `DBusMenuImporter`, `GTKMenuImporter`, the toolkit
modules in `Menu/ToolkitModules`); the real tier of `Tests/AB` (R0.5-2).

Build: `Tests/AB/real/protocols.sh`: starts each real program the chroot
has (GIMP, gedit, FeatherPad, qterminal, Chromium, xterm, Terminal,
TextEdit, Workspace if not running), once with the toolkit module
environment and once without, activates its window and asks the
inspector which source served it (the inspector's `source` per menu; if
it does not report one, add that to the inspector in `Menu/MenuInspector.m`
with a unit test in `t_MenuInspector`, the only change to `Menu/` this
card allows). Writes `rewrite/Menu/PROTOCOLS.md`: one row per program and
environment: program, toolkit, source that served it, time to menu, and
whether org.gtk.Menus served anything the toolkit modules do not.

Done when: PROTOCOLS.md lists every program above with measured values
(two runs agree); if `t_MenuInspector` changed, it passes and Menu builds
with zero warnings.

Do not: change `Menu/` beyond the inspector; any display but 243; commit.
### R0.7 Performance baseline (display 245)

Goal: `rewrite/Menu/Tests/Perf/`, numbers for the old Menu that the rewrite
must clear, measured the same way for any `MENU_BINARY`.

Read first: PLAN.md R0.7; `Tests/AB/session.sh`, `Tests/AB/lib.sh`,
`Tests/AB/menu-inspect.m` (`events` carries times); the stand-ins in
`Tests/Clients`.

Build: `Tests/Perf/perf.sh BINARY OUTDIR` writing `OUTDIR/perf.json` with
- `start_to_bar_ms`, `start_to_first_menu_ms` (median of 5 starts);
- `switch_ms` per protocol (gs-client for native, dbusmenu-client for
  DBusMenu, nomenu-client for added menus): median and 95th percentile
  over 200 focus changes between two windows, measured from the
  `xdotool windowactivate` to the inspector event of the new menu;
- `idle_wakeups_60s` and `idle_cpu_ticks_60s` with 8 stand-ins open
  (from /proc/PID/stat and /proc/PID/status voluntary context switches);
- `storm_cpu_ticks` over a 30 s switch storm;
- `rss_kb_start`, `rss_kb_after_storm` (10 minutes of storm; the hour of
  the plan as `PERF_LONG=1`);
- `dbus_messages_per_switch` for the DBusMenu case (dbus-monitor on the
  session's bus, if installed; else omitted with a note).
`ab.sh perf OLD NEW` (or `Tests/Perf/compare.sh`) prints old, new and the
ratio per number. `Tests/Perf/README.md`, and `Tests/Perf/baseline.json`:
the installed old Menu's numbers, two runs, with their spread.

Done when: two runs on the installed Menu give numbers within 20 % of
each other for every median (say which are noisier and why); no script
needs Python, jq or a new package.

Do not: change `Menu/`; any display but 245; stop processes you did not
start; commit.
### R0.8 Switch-off checks (two cards)

Common: for a QUIRKS row whose special case can be switched off in the
old code (comment out the workaround, set a retry count to 0, skip a
filter, return early), make that one change in a scratch copy, run the
test the row names, and record whether it turns red; then throw the copy
away. A test that stays green with its workaround switched off is a
finding: the row's test does not test it. Never change `Menu/` itself.

Produce: `rewrite/Menu/inventory/switch-off-<card>.md`, one line per row
tried:

```
| Id | What was switched off (file, symbol, the change) | Test run | Red? | Note |
```

and for each row not tried, one line saying why (no test named, a race
the stand-ins cannot force, the code is not switchable without a
rewrite of it). At the end: the rows whose tests stayed green, each with
what a test would need to catch it.

#### R0.8-1 Rows tested by unit tests (no display beyond the private Xvfb of run-unit.sh)
Rows whose `Test today` names a `t_*` unit test. Scratch copy:
`/gershwin/tmp/wa/r08u/Menu` (a fresh copy of `Menu/` per row, or one
copy reset with `cp` between rows). Build only the unit test the row
names (`gmake t_Name` in its Tests/Unit), run it, never the whole Menu.

#### R0.8-2 Rows tested by A/B scenarios (display 243, after R0.5-2)
Rows covered by a scenario of `Tests/AB` (stand-ins and real tier) or a
`Tests/Clients/check-*.sh`. Scratch copy: `/gershwin/tmp/wa/r08a/Menu`;
build Menu there (incremental, `-j4`), never install it, and run the
scenario with `MENU_BINARY` set to the scratch binary.

## Phase 1

### R1.1 Dispositions (four cards, run in parallel, no display)

Common to the four cards:

Goal: a disposition for every QUIRKS row of your sections: what the
rewrite does about it, decided from the code and the evidence, so no
workaround is copied that a fix at the cause makes unnecessary.

Read first: PLAN.md, all of "Phase 1" (the twelve candidate fixes at the
cause) and "Phase 2" (the modules and their budgets); QUIRKS.md, the
header and your sections; for each row the old code it names (`Menu/`,
lines as of c885f157, so search by the symbol names) and its test.

Produce: `rewrite/Menu/inventory/dispositions-<card>.md` with one table,
one line per row of your sections, in QUIRKS order:

```
| Id | Disposition | Module | Test in the rewrite |
```

- Disposition starts with one of these words, then at most 40 words of
  reason:
  - `cause:` fixed at the cause. Name the fix, where it lives (this
    repository: which component; another repository: which, and that it
    needs the owner's answer), and whether the old Menu gains from it.
    Point to the PLAN candidate number when it is one of the twelve.
  - `once:` kept, in exactly one place of the rewrite (the module), with
    what makes it necessary (a program we do not control, a protocol
    rule).
  - `policy:` a rule of `normalizeMenu` (PLAN candidate 7).
  - `model:` made unnecessary by the rewrite's design (one model, explicit
    state, one X thread, one Distributed Objects thread, push instead of
    poll); say which part of the design.
  - `drop:` not needed: dead code, historical, a feature nobody asked for,
    or covered elsewhere (name the row).
  - `bug:` a bug of the old Menu (section 18 and any row whose symptom is
    one): the rewrite gets a test of the correct behavior, marked with the
    id, XFAIL on the old Menu.
  - `open:` cannot be decided from the code; say what measurement decides
    it (R0.6 for org.gtk.Menus, R0.7 for performance, a real program).
- Module: one of the Phase 2 table (Model, D-Bus, Native source, DBusMenu
  source, GMenu source, Focus, Bar state, Bar UI, Shortcuts, App names,
  Quit and Force Quit, Search, System, Status items host, Inspector), or
  `-` for drop.
- Test in the rewrite: the unit test (name a t_ file and set) or A/B
  scenario (Tests/AB/scenarios name, existing or to be written) that will
  hold the behavior; `-` for drop.

At the end of the file, a short list: fixes at the cause that need another
repository (for the owner to decide), and rows where you disagree with
the plan, with the reason.

Done when: every row of your sections has a line (count them: the number
of `| Q` rows of your sections equals the number of lines of your table);
no disposition is longer than 50 words.

Do not: change QUIRKS.md, PLAN.md or any code; start sessions or builds;
commit. Report the counts per disposition word.

#### R1.1-A Sections 1 to 3 and 19 (bar state and focus, window scanning, bar window and drawing, timers)
#### R1.1-B Sections 4 to 7 (native protocol, DBusMenu, org.gtk.Menus, toolkit modules; rows that depend on R0.6 are `open:`)
#### R1.1-C Sections 8 to 11 (tracking, keyboard and shortcuts, Quit and Force Quit, search, media)
#### R1.1-D Sections 12 to 18 (status items host, system, startup, other, historical, dead code, suspected bugs)

### S2 Focus, bar state and the added menu
Goal:      MenuNext follows the active window on an X thread of its own and
           shows what the old Menu shows for windows without menus (the
           system menu alone, the desktop, the added application-name menu
           with Quit), with the same pixels and inspector tree.
Read:      ARCHITECTURE.md (all; sections 2, 5, 6 and 8 most), SLICES.md
           (S1), the QUIRKS rows whose Module is Focus, Core, App names or
           Bar UI (grep "Module: Focus" etc. in QUIRKS.md), and in the old
           Menu: MenuBarStateMachine.[hm] with Tests/Unit/t_MenuBarStateMachine.m,
           MenuUtils.m (window facts, names, dialogs, desktop), WindowMonitor.m,
           MenuDesktopEntryNames.[hm], MenuTransientOwner.[hm],
           MenuXErrorTrap.[hm], AppMenuWidget.m (AppMenuView, the system
           menu's title item in buildCachedSystemMenu, setupMenuViewWithMenu,
           showAddedMenuOnlyForWindow, the added menu), MenuQuitController.m
           (Quit of a window without menus) and MenuController.m
           (inspectorBarState).
Produce:   in rewrite/Menu:
           - Sources/X/MBXThread (the one X connection of Menu's own,
             selecting PropertyNotify on the root and StructureNotify and
             property changes on client windows, a pipe that wakes the main
             run loop, a command queue drained between X events) and
             MBXFocus (window facts: pid, WM_CLASS, names, transient-for,
             dialog, desktop, menu window; burst collapse on a drained
             queue, no coalescing timer; _NET_ACTIVE_WINDOW 0 is "no
             decision yet"), MBXErrorTrap (chained after the backend's
             handler, drops errors on vanished windows).
           - Sources/Core/MBBarState (port of MenuBarStateMachine with the
             changes the QUIRKS dispositions name: no retry ticks; a window
             whose menus are not there yet shows its added menu) and
             MBAppNames (port of the naming rules and desktop entries).
           - Sources/Model/MBMenuNode as ARCHITECTURE.md section 3 says, as
             far as S2 needs it (the added menu and the system menu title).
           - Bar titles: a horizontal NSMenuView subclass inside MBBarView,
             as the old AppMenuView, the bar view painting the background
             first (so pixels equal the old bar's); correct ARCHITECTURE.md
             section 6 to say so. The system menu item at the left with the
             old Menu's title and image; its submenu may stay minimal (S8
             fills it). The added menu's Quit sends what the old Menu sends
             to a window without menus.
           - The inspector source reporting the real bar state, window,
             pid, applicationName and shown menu (keys as the old Menu).
           - Tests/Unit (hand-written GNUmakefile as Menu/Tests/Unit, never
             gnustep-tests) with t_BarState (the ported cases plus the
             changed ones), t_AppNames, t_FocusWindows (live, private Xvfb)
             and t_XErrorTrap; wire the suite into Tests/ci-build.sh (it
             builds Tests/Unit if present) and list how to run it in
             SLICES.md.
           - A section "S2" in SLICES.md like the S1 one (lines, checks,
             decisions, open items). Every timer you add goes into the
             ARCHITECTURE.md timers table first.
Done when: - gmake in rewrite/Menu and in rewrite/Menu/Tests/Unit with zero
             warnings; every ./obj/t_* passes.
           - With MenuNext installed to SYSTEM from the build copy, on
             display :247:
             `AB_DISPLAY=247 AB_ROOT=/tmp/s2ab sh ab.sh compare /System/Library/CoreServices/Applications/Menu.app/Menu /System/Library/CoreServices/Applications/MenuNext.app/MenuNext nomenu-default nomenu-class nomenu-generic-class nomenu-dialog nomenu-desktop-entry nomenu-entry-removed nomenu-helper-windows bar-geometry`
             reports every step "same" (or "differs" only where a QUIRKS
             disposition says the old behavior is a bug, recorded in
             SLICES.md), no FAIL; plus any desktop / quit-menuless
             scenario that exists in scenarios/.
           - loc.sh of Sources stays within the budget of the modules
             touched (PLAN.md Phase 2 table, 30 % slack).
Do not:    touch Menu/ (the old Menu) except to read; touch the Display
           pane; start MenuNext on :274; implement the native or D-Bus
           sources (S3, S5) or dropdown keyboard navigation (S4). Work in
           your own build copy /gershwin/tmp/wa/s2/ (copy the repository
           tree there with cp -r; build only there), so the build copy at
           /gershwin/tmp/wa/gc used by other agents is not disturbed;
           install MenuNext to SYSTEM from your copy.

### S3 Native menus over Distributed Objects
Goal:      GNUstep programs (through the theme's menu client) and the
           toolkit modules push their menus to MenuNext over the native
           protocol, and MenuNext shows them with the old Menu's trees and
           pixels, its application menu normalized as the old Menu does it.
Read:      ARCHITECTURE.md (sections 2, 3, 4 most), SLICES.md (S1, S2:
           what exists and how it was decided), PROTOCOLS.md if it exists,
           the QUIRKS rows whose Module is Native source or Model, and in
           the old Menu: GNUStepMenuIPC.h (the protocol, shared as is),
           GNUStepMenuImporter.[hm], GNUStepMenuActionHandler.[hm],
           MenuDOWorker.[hm] (why one never-ending thread), MenuInfoSubmenu,
           MenuShortcutItems, MenuWindowMemory, MenuPushGate,
           MenuContentsMatch, MenuApplicationActivation, MenuProcessLiveness,
           and the parts of AppMenuWidget.m that load a window's or an
           application's menu; the toolkit modules in Menu/ToolkitModules
           only for what they send.
Produce:   in rewrite/Menu:
           - Sources/Native/MBDOThread (the one never-ending DO thread: the
             server's receive port registered under the old Menu's name, and
             every request Menu sends, each with a 2 s request and reply
             timeout) and MBNativeSource (the MBSource of ARCHITECTURE.md
             section 4: menus per window and per application as MBMenuNode
             trees, activation by path, the enabled-state refresh when a
             menu opens, unregister and dead programs), events to the main
             thread through the core.
           - Sources/Model: MBMenuNode as far as S3 needs it, and
             MBNormalizeMenu for the application menu (the Info submenu
             flattened into the first menu, About <App>, what the old Menu
             does to a GNUstep program's first menu); keep it pure.
           - The core shows a window's pushed menus (windowMenus,
             applicationMenus) and replaces the added menu when menus
             arrive later (no waits, S2 decided).
           - Unit tests in Tests/Unit: t_NormalizeMenu, t_MenuNode (the
             protocol's menu data to nodes and back to NSMenu, every key the
             old importer reads), t_NativeSource (an in-process client
             against the server on a private name: push, update, unregister,
             activation path, a client that dies or hangs never blocks or
             crashes MenuNext), t_DOThread.
           - Decide what to do with GershwinBehaviors loading into MenuNext
             (it does, as the process is named Menu): make sure its menu
             relaunch logic and its client side cannot talk to MenuNext's own
             server in a way that blocks; record the decision.
           - "S3" in SLICES.md like S1 and S2. Every timer you add goes
             into the ARCHITECTURE.md timers table first.
Done when: - gmake in rewrite/Menu and Tests/Unit with zero warnings; every
             ./obj/t_* passes (all of them, the S2 ones too).
           - MenuNext installed to SYSTEM from your build copy; on display
             :248: `AB_DISPLAY=248 AB_ROOT=/tmp/s3ab sh ab.sh compare
             /System/Library/CoreServices/Applications/Menu.app/Menu
             /System/Library/CoreServices/Applications/MenuNext.app/MenuNext
             gs-default gs-change-menu gs-crash gs-file-first gs-info-submenu
             gs-no-quit gs-slow-menu gs-two-windows gs-windowless` plus the
             nomenu ones: every tree the same and every expect passing on
             both (gs-change-menu and gs-file-first may need S4 and S6:
             record which steps then differ and why). The pixel grabs may
             differ in width until the old Menu runs without status items
             in A/B sessions (another agent is changing session.sh); compare
             the common width then, as S2 did, and say so.
           - Tests/Clients/check-gs-client.sh and check-crash-stress.sh
             (RUNS=40) pass against MenuNext (they take the Menu binary from
             the environment; read them).
           - Focus + Native + Model + Core stay within PLAN budgets (30 %).
Do not:    change Menu/ (except nothing: read only), Tests/AB or Tests/Perf
           (other agents' files), the theme or libs-gui; implement dropdown
           keyboard handling or shortcuts (S4), D-Bus (S5), full Quit rules
           (S6). Build only in your own copy /gershwin/tmp/wa/s3. Never start
           MenuNext on :274.

### S8 About This Computer, Force Quit and the system commands
Goal:      The system menu's commands work in MenuNext as in the old Menu:
           About This Computer, Force Quit (panel and Shift-Command-Escape
           target), Restart, Shut Down, Log Out, Sleep where the old Menu
           offers it, and the power key's short and long press policy.
Read:      ARCHITECTURE.md, SLICES.md, the QUIRKS rows whose Module is
           "Quit and Force Quit" or "System" (about, shutdown, power key),
           and in the old Menu: AboutComputerInfo, AboutComputerPanel,
           ForceQuitPanel, RunningApplicationList, ProcessHogMonitor (only
           what Force Quit shows), SystemActions, MenuPowerKey,
           MenuCloseKey, the power key parts of MenuController.m
           (showShutdownConfirmation, showPowerActionConfirmation, the
           evdev monitor), ../Processes/Process*.m (compiled into the old
           Menu), and rewrite/Menu/Sources/System/MBSystemMenu.m (the
           command names its items carry: about, forceQuit, restart,
           shutDown, logOut, search).
Produce:   in rewrite/Menu, as modules the lead wires in afterwards:
           - Sources/System/MBSystemCommands.[hm]: one entry point
             `+ (BOOL)performCommand:(NSString *)command` for about,
             forceQuit, restart, shutDown, logOut (and sleep if the old
             Menu has it), returning NO for names it does not know; the
             confirmations and the actions as the old Menu does them.
           - Sources/System/MBAboutPanel, Sources/Quit/MBForceQuitPanel,
             the power key policy (pure, tested) and, if the old Menu's
             evdev reading is still needed beside X key grabs, a reader
             that runs on a thread of its own only if ARCHITECTURE.md
             allows it; otherwise say how S4's X thread should take the
             key, and leave the grab to S4. Pure, tested files of the old
             Menu (AboutComputerInfo, MenuPowerKey, ../Processes/*) are
             compiled from there unchanged when they fit, as S1 and S2 did.
           - Unit tests in rewrite/Menu/Tests/Unit (add tools to its
             hand-written GNUmakefile; never gnustep-tests): the panels'
             content and layout (private Xvfb), the commands' dispatch with
             a stand-in for the system calls, the power key policy.
           - A short "S8 (modules)" section in SLICES.md: files, lines
             per module against PLAN budgets, checks, decisions, and the
             exact lines the lead must add to main.m to wire it.
Done when: - gmake in rewrite/Menu (add your files to GNUmakefile) and in
             Tests/Unit with zero warnings; every ./obj/t_* passes.
           - A screenshot comparison of the About panel and the Force
             Quit panel of the old Menu and of MenuNext (a scratch tool
             may open the panels; no change to main.m needed for that) on
             display :249 shows the same content and layout; differences
             are listed with their reason.
Do not:    edit Sources/main.m, Sources/Core, Sources/Native,
           Sources/Model, Sources/X or Sources/BarUI (another agent is
           working there; you may read them); edit Tests/AB or Tests/Perf;
           change Menu/. Build only in /gershwin/tmp/wa/s8. Never start a
           Menu or MenuNext on :274. Never actually restart, shut down or
           log out the machine: test the actions with a stand-in.

### S4 Dropdowns, keyboard, activation and shortcuts
Goal:      Menus open from the bar, are driven by mouse and keyboard as in
           the old Menu, choosing an item reaches the program (native
           today, D-Bus in S5), key equivalents of the shown menus and
           Menu's own shortcuts work desktop-wide, and the title blinks
           when a key equivalent chooses an item.
Read:      ARCHITECTURE.md (2, 3, 6, 7 and the Shortcuts module), SLICES.md
           (S1-S3), the QUIRKS rows whose Module is Bar UI (dropdowns,
           tracking), Shortcuts or Native source (activation), and in the
           old Menu: MenuTrackingKeyboard, MenuFocusReturn, AppMenuWidget.m
           (tracking begin and end, closeOpenMenuTracking, blinkTitle,
           menuNeedsUpdate, the validation request when a menu opens),
           X11ShortcutManager.m, MenuShortcutItems, ShortcutParsing and
           MenuController.m (registerGlobalShortcut, the Command-Space and
           Shift-Command-Escape shortcuts), CustomMenuPanel.m (one-shot
           menu panels, Q097), MenuItemSubmenuSwizzle.
Produce:   in rewrite/Menu:
           - Dropdowns: NSMenu panels built from MBMenuNode on demand,
             one-shot; the enabled states asked from the program when a
             menu opens (DO thread, 2 s bound) and patched when they
             arrive; the bar never replaces a menu while one is open and
             closes the panel it opened when tracking ends.
           - Keyboard: the menu keyboard while a menu is open, focus given
             back to the program afterwards (port MenuTrackingKeyboard and
             MenuFocusReturn with their tests, or compile them from Menu/
             if they fit unchanged).
           - Shortcuts on the X thread: key grabs made from the shown
             menus' key equivalents and from Menu's own (Command-Space for
             search, which only needs to call a hook S7 fills, and
             Shift-Command-Escape for Force Quit, which calls the hook the
             S8 modules provide or logs until they are wired), grabbed
             again when the menus change, one batch per change; a key press
             activates the item through its source and blinks its title
             (the 0.15 s timer of ARCHITECTURE.md).
           - Command-Q for the added menu, as the old Menu.
           - Unit tests: t_ShortcutSet (pure: which grabs a set of menus
             needs, the diff between two sets), t_MenuTrackingKeyboard and
             t_MenuFocusReturn (ported or shared), t_DropdownBuild (nodes to
             NSMenu panels, states patched, one-shot), t_XGrabs (live,
             private Xvfb: grab, ungrab, a key press reported once).
           - "S4" in SLICES.md like the others.
Done when: - gmake in rewrite/Menu and Tests/Unit, zero warnings; every
             ./obj/t_* passes (all tools, also those of earlier slices).
           - MenuNext installed to SYSTEM from your copy; on display :248
             `ab.sh compare` of the old and new Menu on every gs-*,
             nomenu-* and bar-geometry scenario: no tree difference, no
             FAIL; and the keyboard and shortcut scenarios that exist in
             scenarios/ (add gs-menu-keyboard and gs-shortcut if none
             exist: open a menu with the mouse, move with the arrow keys,
             choose with Return; press a program's key equivalent with the
             bar closed; both check what the stand-in program received).
             New scenario files are yours to add; do not edit lib.sh or
             the other runner files (another agent owns them): if a helper
             is missing, write it inside your scenario file.
           - Tests/Clients/check-gs-client.sh passes against MenuNext.
           - Modules within their PLAN budget plus 30 %.
Do not:    change Menu/, the theme or libs-gui; touch Sources/System or
           Sources/Quit (another agent is building the S8 modules there;
           you may read them); edit the shared makefiles and SLICES.md other
           than by small in-place edits right after re-reading them;
           implement D-Bus (S5) or search (S7). Build only in your own copy
           /gershwin/tmp/wa/s4. Never start MenuNext on :274.

### S5 (modules) D-Bus and the DBusMenu source
Goal:      Programs that export their menus over D-Bus (com.canonical.dbusmenu
           with the registrar com.canonical.AppMenu.Registrar: Electron,
           Chromium, Firefox, KDE and GTK programs with appmenu modules)
           get their menus into MenuNext as into the old Menu, without
           polling, as modules the lead wires into the core afterwards
           (S4 owns main.m and Core meanwhile).
Read:      ARCHITECTURE.md (2 threads: D-Bus runs on the main run loop
           through libdbus's watch, timeout and dispatch callbacks; 4
           sources; 8 timers), SLICES.md (S3 shows the shape a source has:
           MBNativeSource, its events and delegate), the QUIRKS rows whose
           Module is "DBusMenu source" or "D-Bus" (about 40, Q104, Q134-Q172,
           Q231-Q237, Q344-Q353, S02), and in the old Menu: DBusConnection,
           DBusMenuImporter, DBusMenuParser, DBusMenuLayout,
           DBusMenuActionHandler, DBusMenuShortcutParser, DBusSubmenuManager
           (about 4,500 lines; read for behavior, write anew), and
           Tests/Clients/dbusmenu-client.c with check-dbusmenu-client.sh and
           Tests/AB/scenarios/dbusmenu-*.sh.
Produce:   in rewrite/Menu:
           - Sources/DBus/MBDBus.[hm]: a small typed wrapper on libdbus
             (session bus, calls with a 2 s bound and a reply block, signal
             matches, exporting an object for the registrar, variants to
             Foundation values), dispatched on the main run loop through
             libdbus's callbacks; no thread, no polling timer.
           - Sources/DBus/MBDBusMenuSource.[hm]: the registrar
             (RegisterWindow, UnregisterWindow, GetMenuForWindow, owned
             name taken over as the old Menu does), GetLayout into
             MBMenuNode (the same node keys and leaf tokens of the form
             {"dbus": YES, "service", "path", "id"} so MBCore can route
             activation), LayoutUpdated and ItemsPropertiesUpdated,
             NameOwnerChanged for programs that go away, AboutToShow before
             a submenu opens, Event "clicked" for activation, shortcuts
             parsed as the old Menu does, the late export fallback of Q155
             (asked again when the name appears, bounded), events and a
             delegate shaped like MBNativeSource's.
           - Pure parts (layout to node, shortcut parsing, the registry of
             windows keyed so a reused window id cannot touch a new
             registration) in files of their own with unit tests in
             Tests/Unit (hand-written GNUmakefile; never gnustep-tests):
             t_DBusMenuLayout, t_DBusShortcut, t_DBusRegistry, and a live
             t_DBusMenuSource against Tests/Clients/dbusmenu-client on a
             private bus (dbus-run-session or a private dbus-daemon,
             never the session bus of :274).
           - An "S5 (modules)" section in SLICES.md: files, lines per module
             against PLAN budgets (D-Bus 500, DBusMenu source 1,000, plus
             30 %), checks, decisions, and the exact lines the lead must
             add to main.m and MBCore to wire it (how a D-Bus menu event
             becomes the same core event a native one does, how a leaf
             token reaches -activate:).
Done when: - gmake in rewrite/Menu (add your files to its GNUmakefile, link
             -ldbus-1 the way Menu/GNUmakefile does on every UNAME_S) and
             in Tests/Unit with zero warnings; every ./obj/t_* passes.
           - A scratch tool (not committed, or under Tests/Unit if it is a
             test) runs the source on a private bus against
             dbusmenu-client in each of its modes the scenarios use
             (default, children, late export 600 and 3000, layout update,
             no quit, props only) and prints the node trees; they match
             what the old Menu's inspector shows for the same scenario
             (run the old Menu with ab.sh's session.sh on display :247).
Do not:    edit Sources/main.m, Sources/Core, Sources/Native, Sources/X,
           Sources/BarUI, Sources/System, Sources/Quit (other agents; you
           may read them); edit Tests/AB runner files or Tests/Perf;
           change Menu/. Build only in /gershwin/tmp/wa/s5, with -j2 at
           most. Never start a Menu or MenuNext on :274.

### S6 Menu policies and Quit
Goal:      Every rule the old Menu applies to a program's menus before
           showing them, and every way of quitting, behaves in MenuNext as
           in the old Menu (or as QUIRKS decided where the old one was
           wrong): missing Quit added, Quit moved out of a File-like first
           menu into an added application menu (GIMP), the GNUstep Info
           submenu flattened into the first menu (Info -> About <App>),
           Quit of programs without menus, Command-Q, quitting a program
           that does not answer.
Read:      ARCHITECTURE.md, SLICES.md (S2, S3 and S4 decisions), the QUIRKS
           rows whose Module is "Model" or "Quit and Force Quit" (check
           which are not yet done: look for "to write" and compare with
           Sources/Model/MBNormalizeMenu.m and Sources/Core), and in the
           old Menu: MenuQuitPolicy (compiled into MenuNext already),
           AppMenuWidget.m (normalizeMenu and the quit paths),
           MenuInfoSubmenu, MenuApplicationActivation, and the tests
           t_MenuQuitPolicy, t_MenuInfoSubmenu; Tests/AB/real/gimp.sh and
           quit-menuless.sh.
Also:      wire the D-Bus source (S5) into Sources/main.m and MBCore first:
           the exact lines are in SLICES.md, section "S5 (modules)",
           "Wiring" (MBDBus and MBDBusMenuSource started after the X
           thread, the delegate turning its events into the core's
           register/unregister/forget calls, requestMenuForWindow and
           windowGone forwarded, activation of leaves whose token has
           "dbus", aboutToShow when a dropdown of a D-Bus node opens, the
           empty root title given the program's name in -menusOf:title:,
           a native registration kept over a dbusmenu one for the same
           window, Q100). Then the D-Bus differences left by S5 are yours:
           the moved Quit titled "Quit <Program>" (Q285) and the added
           menu with Quit for a D-Bus program without one (Q266); the
           dbusmenu-* scenarios join the Done-when compare.
Produce:   in rewrite/Menu: the missing rules in MBNormalizeMenu (pure,
           MBMenuNode values) with cases in t_NormalizeMenu; the quit
           actions (polite quit over the program's own protocol, then the
           window manager's close, then TERM, as the old Menu does, with
           the old timeouts recorded in ARCHITECTURE.md's timer table) in
           Sources/Quit or Sources/Core with a unit test using stand-ins;
           A/B scenarios for anything not yet covered (gs-quit-key,
           nomenu-quit-unanswered or as fits) in Tests/AB/scenarios; an
           "S6" section in SLICES.md.
Done when: - gmake in rewrite/Menu and Tests/Unit (-j1) zero warnings, every
             ./obj/t_* passes.
           - MenuNext built and installed to SYSTEM from your copy; on
             display :246 `ab.sh compare` of the installed old Menu and
             MenuNext on every gs-*, nomenu-* and dbusmenu-no-quit (if the
             D-Bus source is wired by then) and your new scenarios: no tree
             difference, no FAIL, except rows QUIRKS marks as bugs of the
             old Menu (the runner's known-bug list).
           - Modules within PLAN budget plus 30 %.
Do not:    edit Sources/DBus, Sources/Search, Sources/System or the A/B
           runner files (lib.sh, ab.sh, session.sh, menu-inspect.m); edit
           Sources/main.m only by small in-place edits right after
           re-reading it (another agent wires the search there); change
           Menu/. Build only in /gershwin/tmp/wa/s6, -j2 at most. Never
           start a Menu or MenuNext on :274.

### S7 Search
Goal:      Command-Space opens the search as in the old Menu: actions of
           the current program's menus (D-Bus menus asked with AboutToShow
           before they are indexed, once the D-Bus source is wired),
           launching programs from the Applications folders and desktop
           entries, bringing a running windowless program forward with its
           menus shown (task 45 of the old Menu), and the focus given back
           to the program when the search closes.
Read:      ARCHITECTURE.md, SLICES.md (S4: the search hook, MBXFocusReturn
           ported but not wired), the QUIRKS rows whose Module is "Search"
           (about 35), and in the old Menu: ActionSearch.m (1,657 lines;
           read for behavior, write anew and shorter), ActionSearchFocus,
           the search parts of MenuController.m and AppMenuWidget.m,
           MenuDesktopEntryNames (compiled into MenuNext already), the
           tests t_ActionSearchFocus and any search uitest, and
           Tests/AB/real (launch and windowless scenes).
Produce:   in rewrite/Menu: Sources/Search/MBSearchIndex (pure: menu nodes
           and program entries into ranked results, the old ranking rules)
           and MBSearchPanel (the panel, keyboard, results list, drawn
           through the theme like the old one), wired from the
           `{command: search}` hook in main.m's -activateNode: (small
           in-place edit after re-reading main.m), MBXFocusReturn wired for
           the focus; launches off the main thread as QUIRKS Q393 decided;
           unit tests t_SearchIndex (pure) and t_SearchPanel (private Xvfb:
           layout, keyboard, choosing a result); A/B scenarios
           gs-search-action (Command-Space, type, Return reaches the
           stand-in) and search-launch (launch a stand-in through its
           desktop entry); an "S7" section in SLICES.md.
Done when: - gmake in rewrite/Menu and Tests/Unit (-j1) zero warnings, every
             ./obj/t_* passes.
           - A screenshot of the search panel with the same query under the
             old Menu and MenuNext (display :247) shows the same layout;
             differences listed with their reason.
           - MenuNext installed to SYSTEM from your copy; `ab.sh compare`
             on your new scenarios and every gs-* scenario: no difference,
             no FAIL.
           - Search module within PLAN budget (900) plus 30 %.
Do not:    edit Sources/Model, Sources/Core, Sources/DBus, Sources/Quit,
           Sources/System or the A/B runner files; change Menu/. Build only
           in /gershwin/tmp/wa/s7, -j2 at most. Never start a Menu or
           MenuNext on :274.

### S9 Media
Goal:      The media keys (volume, mute, brightness, microphone mute, play,
           pause, next, previous, WLAN and rfkill on the BSDs) and the media
           players (MPRIS on the session bus and the native player over
           Distributed Objects) work in MenuNext as in the old Menu, as the
           Media module of PLAN (its own module, not part of the media
           status item); decide here whether MPRIS belongs in the core or in
           the media status item and record the decision in SLICES.md.
Read:      ARCHITECTURE.md, SLICES.md (S4: the shortcut set and the X
           grabs; S5: MBDBus, which MPRIS uses instead of a thread of its
           own), the QUIRKS rows Q337-Q362, and in the old Menu:
           MediaKeyController, MediaHub, MPRISMediaController, GSMediaControl
           (the protocol native players use), the media parts of
           X11ShortcutManager and MenuController, and the tests t_MediaHub,
           t_MPRISMediaController.
Produce:   in rewrite/Menu: Sources/Media (media keys through S4's grabs,
           the backends created off the main thread as Q339 says, MPRIS on
           MBDBus without polling where signals suffice and with the bounded
           full read Q347 keeps, the native player hub under the old DO
           name so existing players work unchanged), unit tests (pure parts,
           a live MPRIS test against a stand-in player on a private bus, a
           native stand-in player over DO), A/B or stand-in checks for the
           keys (xdotool key XF86AudioPlay reaches the stand-in player), and
           an "S9" section in SLICES.md with the wiring it did in main.m.
Done when: - gmake in rewrite/Menu and Tests/Unit (-j1) zero warnings, every
             ./obj/t_* passes.
           - With MenuNext installed to SYSTEM from your copy on display
             :248: the play key reaches an MPRIS stand-in and a native
             stand-in, volume keys change the stand-in sound backend (or
             the real one if the chroot has none, without making noise),
             and the media status item of the old Menu (extras) still shows
             the players when it runs against MenuNext's hub.
           - Media module within PLAN budget (500) plus 30 %.
Do not:    edit Sources/Search (another agent), Sources/DBus other than
           small additions the MPRIS client needs (say which), the A/B
           runner files, or Menu/. Small in-place edits of main.m,
           GNUmakefile, Tests/Unit/GNUmakefile and SLICES.md only right
           after re-reading them. Build only in /gershwin/tmp/wa/s9, -j2 at
           most. Never start a Menu or MenuNext on :274.

### S10 Takeover, crash handler, startup and exit
Goal:      MenuNext starts, runs and ends like the old Menu: one bar per
           display (a new instance takes over from a running one, Menu and
           MenuNext count as the same program during the A/B period, PLAN
           "Status items" note), crash reports for early failures, the
           window watchdog, startup with the window manager (bar at login
           without a focus change), clean exit (grabs released, extras
           closed in order), signals (hangup, lost stdout), no Dock icon,
           timers that keep running while a menu is open.
Read:      ARCHITECTURE.md, SLICES.md (all), the QUIRKS rows of section 14
           (Q424-Q437) and the rows naming takeover, crash handler or
           watchdog (Q033, Q042, Q064, Q065, Q118, Q130, Q428), and in the
           old Menu: MenuInstanceTakeover, CrashHandler, MenuWindowWatchdog,
           MenuApplication.m, main.m, the start and exit parts of
           MenuController.m, and the tests t_MenuInstanceTakeover,
           t_MenuWindowWatchdog.
Produce:   in rewrite/Menu: the takeover (compiled from Menu/ when it fits
           unchanged, as earlier slices did, else Sources/System), the crash
           handler, startup and exit in main.m, unit tests for the pure
           parts, A/B scenarios menu-restart (exists in Tests/AB/real: run
           it) and takeover (start MenuNext while the old Menu runs and the
           other way round: exactly one bar afterwards, menus shown), and
           an "S10" section in SLICES.md. Remove the "MenuNext must not run
           where Menu runs" limitation from SLICES.md once it is true.
Done when: - gmake in rewrite/Menu and Tests/Unit (-j1) zero warnings, every
             ./obj/t_* passes.
           - On display :249 with MenuNext installed to SYSTEM from your
             copy: start either Menu, then the other: one bar, the newer
             one, menus shown; kill -SEGV MenuNext: a crash report is
             written as the old Menu writes one and the session supervisor
             (or the A/B session) restarts it; SIGHUP and a closed stdout do
             not end it.
           - System module within PLAN budget (1,200) plus 30 %.
Do not:    edit Sources/Search, Sources/Media (other agents), the A/B
           runner files, or Menu/ (say what Menu/ would need, the lead
           changes it on dev). Small in-place edits of main.m, GNUmakefile,
           Tests/Unit/GNUmakefile and SLICES.md only right after re-reading
           them. Build only in /gershwin/tmp/wa/s10, -j2 at most. Never
           start a Menu or MenuNext on :274.

### S11 Status items: the library and the host (PLAN "Status items" parts 1 and 2, rewrite side)
Goal:      The documented status bar interface works: `Libraries/StatusBar`
           (libStatusBar) completes libs-gui's placeholder `NSStatusBar`,
           `NSStatusItem` and `NSStatusBarButton` (current members: `button`,
           `visible`, `behavior`, `autosaveName`, `length` with
           `NSVariableStatusItemLength` and `NSSquareStatusItemLength`, menu
           versus action on click, removal), and MenuNext hosts the items on
           the right of its bar natively: placing, order kept by
           `autosaveName`, overflow when they do not fit (Q374). The clock
           is the first item moved: `Menu/StatusItems/Clock.bundle` whose
           principal class creates its `NSStatusItem` through
           `[NSStatusBar systemStatusBar]` and nothing else of ours.
Read:      PLAN.md "Status items" (the mapping table, names, parts),
           ARCHITECTURE.md (status items rows, timers), QUIRKS rows naming
           extras or status items (grep "extra", "status item", Q374), the
           old Menu's MenuExtraManager.m, GSMenuExtra*.{h,m},
           GSExtrasMenuView.m, MenuExtras/ClockExtra, the installed
           libs-gui headers NSStatusBar.h, NSStatusItem.h,
           NSStatusBarButton.h (the names to keep).
Rules:     clean-room from the published documentation of the interface
           only; libs-gui's sources (LGPL) are read for how its placeholder
           is built, never copied. Theme agnostic: draw with the theme's
           menu bar item drawing and colors, never our own constants. The
           words of the "Names" paragraph: status items in code, "Menu Bar
           Items" in what people see. Old defaults keys (GSMenuExtraOrder,
           GSMenuExtraEnabled) read once and written as autosaveName keys.
Produce:   Libraries/StatusBar (GNUmakefile like the other libraries, unit
           tests in Libraries/StatusBar/Tests for every documented member,
           added to Tests/run-unit.sh SUITES); rewrite/Menu/Sources/StatusItems
           (the host); the Clock status item bundle built by rewrite/Menu
           (sources may live in Menu/StatusItems/Clock if the old Menu is
           to load it later; say so in SLICES.md); A/B scenario
           status-items (clock shown, order kept after restart); an "S11"
           section in SLICES.md; budget rows in PLAN.md (library about 600,
           host 500).
Done when: - gmake in Libraries/StatusBar, rewrite/Menu and its Tests/Unit
             (-j1) zero warnings, every test passes.
           - On a private display with MenuNext installed to SYSTEM from
             your copy: the clock shows at the right, its menu opens and
             closes by mouse and keyboard, the time changes on the minute,
             the bar's other menus unchanged (screenshot compare).
           - A small GNUstep program linking libStatusBar inside MenuNext's
             process is not required; programs' items are part 4 (later).
Do not:    edit Menu/ (old Menu: say what its adapter would need, the lead
           does it on dev), Sources/System, Sources/X (S10 agent), the A/B
           runner files. Small in-place edits of main.m, GNUmakefile,
           Tests/Unit/GNUmakefile, SLICES.md, PLAN.md only right after
           re-reading them. Build only in /gershwin/tmp/wa/s11, -j2.

### S12 Status items: battery, CPU, RAM, brightness, keyboard, sound, Bluetooth
Goal:      Seven more of the old Menu's extras run as status items in
           MenuNext, each a bundle in `StatusItems/<Name>` like the Clock
           (S11): its principal class creates its `NSStatusItem` through
           `[NSStatusBar systemStatusBar]`, imports `StatusBar.h` and the
           backend it needs from `Libraries/`, nothing else of Menu's. They
           share one small base for refresh timers that run only while
           the item is shown (ARCHITECTURE "Timers": Status item refresh),
           at most once a second. Pure parts of the old extras
           (`Menu/MenuExtras/<Name>Extra`) are compiled unchanged where
           they fit, as S11 did with WorldClockList.m; their existing unit
           tests (t_BatteryLidMenuItem, t_BatteryRefresh, t_RAMUsage,
           t_CPUGovernorBackend, t_BluetoothMenuState,
           t_SoundJackAlertPolicy, t_SoundJackSettingsModel in
           Menu/Tests/Unit) are completed first where they miss
           behavior the item has (phase 0 rule) and then run against the
           moved code too.
           Also: MenuNext reads and writes the old Menu's defaults domain
           (ARCHITECTURE section 9, PLAN "A/B setup": both read the same
           domain), which S11 found it does not (GNUstep names it after
           the bundle identifier, MenuNext's own); the status items' keys
           and the old-key move follow.
Read:      SLICES.md S11, PLAN.md "Status items", ARCHITECTURE.md (timers,
           section 9), the QUIRKS rows naming these extras (grep each
           name), Menu/MenuExtras/{Battery,CPU,RAM,Brightness,Keyboard,
           Sound,Bluetooth}Extra, their tests, rewrite/Menu/StatusItems/Clock.
Produce:   StatusItems/{Battery,CPU,RAM,Brightness,Keyboard,Sound,Bluetooth}
           and the base (StatusItems/Common or a small static part of
           libStatusBar, say which and why), built and installed by
           rewrite/Menu's GNUmakefile as the Clock is; unit tests;
           the A/B scenario status-items extended (each item shown, its
           menu opens); an "S12" section in SLICES.md with the lines of each.
Done when: - gmake in Libraries/StatusBar, rewrite/Menu, Tests/Unit (-j1)
             zero warnings, every test passes.
           - On a private display with MenuNext installed to SYSTEM from
             your copy: each item shows, its menu opens by mouse and
             keyboard, values change (CPU, RAM; battery and brightness
             where the chroot has none: say what shows), side by side with
             the old Menu's extras at the same moment (screenshots).
           - The items together under 1,600 lines (old: 1,637 plus the
             shared extras code), 30 % slack.
Do not:    edit Menu/ (say what the old Menu would need), Sources/System or
           Sources/X (S10 agent), the A/B runner files. Small in-place
           edits of main.m, GNUmakefile, Tests/Unit/GNUmakefile, SLICES.md
           only right after re-reading them. Build only in
           /gershwin/tmp/wa/s12, -j2.

### S13 Status items: WLAN, media, notifications, build monitor
Goal:      The last four of the old Menu's extras run as status items in
           MenuNext, as S11 and S12 did (bundles in `StatusItems/<Name>`,
           `NSStatusItem` through `[NSStatusBar systemStatusBar]`, the
           refresh base of S12, pure old files compiled unchanged where
           they fit, their unit tests completed first and run against the
           moved code: t_WLANMenuListPolicy, t_MPRISMediaController,
           t_MediaHub, t_Notification* in Menu/Tests/Unit). WLAN keeps its
           wlanauth helper; media talks to MenuNext's media hub (S9,
           Sources/Media) the way the old media extra talks to the old
           hub, not a second MPRIS client; notifications keep their
           D-Bus server (org.freedesktop.Notifications) and their stack of
           bubbles: say whether the server belongs in the item's bundle or
           in the core, and why. The build monitor keeps its Build.app
           connection.
Read:      SLICES.md S9, S11 and S12 (when committed; if S12 is not yet,
           read its card and use the Clock as the pattern), the QUIRKS
           rows naming these extras, Menu/MenuExtras/{WLAN,Media,
           Notifications,BuildMonitor}Extra and their tests.
Produce:   StatusItems/{WLAN,Media,Notifications,BuildMonitor}, built and
           installed by rewrite/Menu's GNUmakefile; unit tests; the
           status-items scenario extended; an "S13" section in SLICES.md.
Done when: - zero warnings, every test passes (Libraries/StatusBar,
             rewrite/Menu, Tests/Unit -j1).
           - On a private display with MenuNext installed to SYSTEM from
             your copy: each item shows and its menu opens; a notification
             sent with notify-send (or a D-Bus call) shows its bubble; the
             media item follows a player of Tests/Clients (mpris-client);
             WLAN shows what the chroot has (say what).
           - The four together under 2,700 lines (old: 3,641), 30 % slack.
Do not:    edit Menu/, Sources/System, Sources/X, the A/B runner files, or
           StatusItems of S12 (another agent; share its refresh base only
           once committed, else write to it and say so). Small in-place
           edits of main.m, GNUmakefile, Tests/Unit/GNUmakefile, SLICES.md
           only right after re-reading them. Build only in
           /gershwin/tmp/wa/s13, -j2.

### V1 Switch readiness: the whole A/B suite, the performance numbers, DIFFERENCES.md
Goal:      Measure where MenuNext stands against PLAN "Phase 7: switch":
           every scenario of both tiers compared, every perf number of
           Tests/Perf against the old Menu, and each difference either an
           intended improvement (written into DIFFERENCES.md with its
           QUIRKS row) or a regression (listed for a fix card).
Steps:     1. Install the old Menu from this tree's `Menu/` (it carries
              dev's fixes, the inspector's "source" field among them) and
              MenuNext with libStatusBar, libBacklightBackend and the
              status items, all to SYSTEM; nothing in /Local.
           2. `ab.sh compare` on every scenario of Tests/AB/scenarios and
              Tests/AB/real, with status items on (AB_EXTRAS=1) and off.
              Rerun a difference three times before calling it one;
              record the flaky ones with their rate.
           3. `Tests/Perf/compare.sh` (or ab.sh perf) old against new, two
              runs each, with the spread.
           4. Write rewrite/Menu/DIFFERENCES.md: one row per intended
              difference (scenario, step, old, new, QUIRKS row, why it is
              better), and a section "Regressions" with each one that is
              not intended: scenario, what differs, a guess at the module.
Done when: every scenario has a result row (same, intended, regression,
           flaky, cannot run here and why) in DIFFERENCES.md or a results
           table next to it; perf table old/new/ratio.
Do not:    change code (Menu/, Sources/, StatusItems/): findings only.
           Displays 243 and 245 only. Stop only processes you started.

### S14 Status items: the host's remaining behavior
Goal:      MenuNext's status items host does what the old extras host
           does beyond showing them: Command-drag an item to move it or
           off the bar to remove it (`NSStatusItemBehaviorRemovalAllowed`,
           saved under its `autosaveName`, the drag rows of QUIRKS); a
           change of the enabled items made by the Menu preference pane or
           another process reaches the bar (Q377: the pane's distributed
           notification, defaults synchronized first); bundles installed
           or removed while Menu runs are picked up (Q382); a highlighted
           item's image follows the theme's highlight (Q363); items slide
           to new places when the group changes (Q386). Each as the QUIRKS
           disposition says (read it: some rows were decided "drop" or
           "change").
Read:      SLICES.md S11 to S13, the QUIRKS rows Q360-Q395 and every row
           naming drag, Sources/StatusItems, Libraries/StatusBar, the old
           Menu's MenuExtraManager.m, GSExtrasMenuView.m,
           TintedMenuItemCell.m and MenuPrefPane (what it writes and posts).
Produce:   the code in Sources/StatusItems (and libStatusBar where the
           documented interface needs it), unit tests, the A/B scenario
           status-items extended where a stand-in can drive it, an "S14"
           section in SLICES.md, ARCHITECTURE timer rows for any new timer.
Done when: zero warnings, every test passes; on a private display: an
           item moved by Command-drag keeps its place after a restart, one
           dragged off is gone and comes back from the pane; ticking an
           item in the Menu preference pane shows it within a second.
Do not:    edit Menu/ (old Menu) or the status item bundles
           (StatusItems/*, another agent); install to /System only from
           your copy and say when (another agent tests the installed
           MenuNext). Build in /gershwin/tmp/wa/s14, -j2.

### R1 Regressions of V1: late D-Bus export, first menu after start, inspector parity
Goal:      The regressions DIFFERENCES.md lists outside the status items
           host are gone, each with a test that failed before:
           - dbusmenu-late-export-3000 and -600: MenuNext shows the menus
             of a program that exports its menu late 1.2 s (0.25 s) later
             than the old Menu, and never after about 6 s. Find what the
             old Menu does that MenuNext's DBusMenu source does not (the
             retry schedule is the same, Q155: look for another trigger,
             e.g. a re-ask on focus, on NameOwnerChanged, on the
             registrar's signals, on the layout or property signals) and
             do it as the QUIRKS disposition allows, unbounded in time
             without polling for ever.
           - start_to_first_menu_ms: the first menu follows the bar by
             55-66 ms in MenuNext against 3-7 ms in the old Menu; find why
             (start order in main.m, the core waiting for a first focus
             report, the X thread's first read) and make the first menu
             follow at once.
           - The A/B suite's unexplained differences that are not
             visible: the inspector's `source` of the application menu
             Menu adds and the grab width with status items on
             (DIFFERENCES.md explains both). Make MenuNext's inspector
             report what the old one reports where the old one is right,
             or teach `ab.sh compare` to treat the difference as explained
             where MenuNext is right (say which and why), so a clean
             compare means no unexplained step.
Done when: zero warnings, every unit test passes; `ab.sh compare` of the
           two late-export scenarios shows MenuNext no later than the old
           Menu in 5 of 5 runs each; perf start_to_first_menu_ms of
           MenuNext no worse than the old Menu's (two runs each, nothing
           else building meanwhile); the stand-in tier with status items
           off has no unexplained step.
Do not:    edit Menu/ (old), Sources/StatusItems, StatusItems/ or
           Libraries/StatusBar (other agents). Build in
           /gershwin/tmp/wa/r1, -j2; displays 243 and 245.

# Menu rewrite plan

Goal: a new Menu in `rewrite/Menu/` that does everything the current
`Menu/` does, with explicit state, one menu model for every protocol and
no workaround that a fix at the cause could make unnecessary. Both versions
are built, installed and tested side by side until the new one is better on
every measure we track; only then does it replace `Menu/`.

Size target: the current Menu has 48,150 lines of source (36,700 without
comments and blank lines), 7,700 of them in `MenuExtras/` and 3,400 in
`ToolkitModules/`. The rewrite aims at 11,000 lines for everything except
the extras and the toolkit modules (40,500 today), and at 15,000 lines
including the extras once phase 6 has shrunk them. Lines are counted by
`rewrite/Menu/Tools/loc.sh` (source lines without blank lines and comments,
tests excluded) so the two trees are measured the same way.

The plan has seven phases. Phases 0 and 1 change no behavior and must be
finished before any rewrite code is written; phase 2 fixes the
architecture; phases 3 to 6 build it in slices, each slice checked against
the old Menu; phase 7 is the switch.

---

## Ground rules for every phase

- **Where the work lives.** The rewrite and everything for it (this plan,
  QUIRKS.md, the cards, the A/B suite, the stand-ins, later the new Menu)
  is on the branch `rewrite`, never on dev. Fixes to the current Menu go to
  dev as before, each with its test, and dev is merged into `rewrite`
  (a merge, never a rebase) so both Menus are compared at the same state.
  dev dropped `rewrite/` in 425c888b; that commit is merged here with the
  "ours" strategy, so merging dev never deletes the rewrite.
- Both trees build in CI on Debian, Arch, FreeBSD and OpenBSD from the first
  commit of `rewrite/Menu`, so the rewrite never rots. Zero warnings in both.
- The old `Menu/` keeps working and keeps getting bug fixes. Every fix to the
  old Menu from now on comes with an A/B scenario or unit test (phase 0) and
  a row in `QUIRKS.md`, so the rewrite inherits it.
- The rewrite installs next to the old one, never over it (section "A/B
  setup"). Only one of the two runs in a session at a time; switching is one
  command.
- Every change to the old Menu during phases 0 and 1 is test-only or a fix
  with its own test; no refactoring there. The point of the old tree is to be
  the reference.
- **Bugs are tested, not copied.** A bug of the old Menu (QUIRKS
  sections 18 and later) is never reproduced in the rewrite. It gets a
  test of the correct behavior, marked with its QUIRKS id: on the old
  Menu its failure is expected (XFAIL; XPASS when the bug did not show),
  on the rewrite it must pass. `ab.sh compare` reports a difference in
  such a scenario as the known bug, not as a regression, as long as the
  rewrite passes. Where a bug is cheap to fix in the old Menu it is fixed
  there too, and its test becomes a plain one (S02).
- **Theme agnostic.** Menu works the same with every GNUstep theme, not
  only Eau. Nothing Menu needs from a program (its menus, its status items)
  may depend on the theme the program draws with: the program side lives in
  GershwinBehaviors.bundle or in our own libraries, loaded through the
  `GSAppKitUserBundles` default, never in a theme. The A/B suite runs its
  GNUstep scenarios under Eau and under the plain GNUstep theme.
- The project rules apply to every agent: AGENTS.md, `Area: summary` commit
  titles, no em dashes, US English, braces on every body, comments that say
  why, none of the forbidden vendor and product names, never DejaVu, at most two builds at once with
  `-j4`, nothing installed to LOCAL, ObjectTesting for unit tests, the new
  file header from AGENTS.md. `AGENT_BRIEF.md` (task R0.1) repeats them
  for subagents.

---

## Phase 0: the safety net (before any rewrite code)

The old Menu's behavior is the specification. Phase 0 writes that behavior
down as tests that run against either binary, so "the rewrite does the
same" becomes a command, not a belief.

### R0.1 Agent brief and task cards
`rewrite/Menu/AGENT_BRIEF.md`: the rules above, how to build and run the
tests in the chroot, the review gate (section "Working with subagents"),
and the template of a task card. Every later task is a card in
`rewrite/Menu/TASKS.md` with: goal, inputs (files, rows of QUIRKS.md), what
to produce, the command that proves it done, and what not to touch.

### R0.2 Quirk inventory: `rewrite/Menu/QUIRKS.md`
One row per special case the old Menu handles. Sources, all three must be
covered:
1. Comments in the code. About 178 comments mention a workaround, race,
   retry, grace period or a specific program (most in `AppMenuWidget.m`,
   `DBusMenuImporter.m`, `GNUStepMenuImporter.m`, `MenuUtils.m`,
   `SystemActions.m`, `MenuController.m`, `WindowMonitor.m`,
   `MenuCacheManager.m`). Search terms: workaround, quirk, hack, race,
   retry, grace, late, never, BadWindow, transient, and program names
   (Chromium, Chrome, Firefox, Electron, GIMP, LibreOffice, Qt, GTK, Java,
   Wine, xterm, Terminal).
2. History: `git log -- Menu` (280 commits) and the commit bodies; every
   commit whose title says what now works or no longer happens describes a
   behavior to keep.
3. `ARCHITECTURE_REVIEW.md`, `OPTIMIZATION.md`, `CACHING.md`, `PROTOCOL.md`
   ("Common Issues"), the toolkit modules' README.

Columns: id (Q001...), symptom as a user sees it, trigger (program,
toolkit, sequence of events), where the old code handles it (file:line),
cause as far as known, test that covers it (filled in by R0.4/R0.5),
disposition (filled in by phase 1: fix at the cause / keep in one place /
drop, with the reason).

Known rows to seed it with (from work already done in this session and the
comments read for this plan):
- Firefox and Chromium register their menu late; the bar shows a basic
  app menu first and swaps in the real one when it arrives.
- `_NET_ACTIVE_WINDOW` is 0 for a moment while Chromium juggles helper
  windows; clearing the bar then made it flicker.
- Chromium's internal helper windows must not count as application windows.
- Electron builds a submenu's children only on AboutToShow.
- Some DBusMenu programs set their X properties before they export the
  interface (exponential backoff retry today).
- Window IDs are reused across relaunches, so a late unregister can remove
  the menu of the new window.
- A GTK program can register its menu under a child window id.
- Menus without Quit (Chromium) get one; programs with no menu at all get an
  app menu with Quit and Command-Q; GIMP's Quit moves out of its first
  menu; GNUstep's Info submenu is flattened to "About <App>".
- A running windowless program (Terminal with no window) launched again from
  search shows its menu.
- BadWindow floods from windows that vanish while being scanned.
- Partial redraws painted a brighter strip across the bar (fixed in
  60095c93).
- Observer removal was a hotspot; idle CPU wakeups; the redraw on window
  switch.
- Submenus a client rebuilds when they open are never fresh in the cache.
- Registering the Distributed Objects name must never block the main thread.
- The strut must follow the bar width after screen changes.
- Shutdown: programs are asked to quit over Distributed Objects first;
  supervised programs that restart themselves are not asked; Menu never
  terminates itself before the power-off.

Done when every comment hit and every behavior commit maps to a row or is
marked "not a behavior" with a reason. Cheap subagents can do the first
pass per file group; I review the merged table.

### R0.3 Inspector: one read-only view into either Menu
Screenshots alone cannot tell "same menu, other pixels" from "other menu".
Both binaries get a small read-only inspection interface, a Distributed
Objects name `io.github.gershwin-desktop.MenuInspector` enabled only when
the default `MenuInspectorEnabled` is YES. It answers:
- the bar state (the state machine's state name), the app name shown, the
  window id and pid the bar is for,
- the app menu as a property list (titles, key equivalents, enabled,
  state, submenus, separators),
- the extras shown and their order, the bar's frame and strut,
- event timestamps: last focus change seen, last menu shown, with the X
  server time and the monotonic clock.

In the old Menu this is one new file plus a few lines in `MenuController`
(test-only, off by default). `UIBridge` was considered and rejected as the
primary way: it sees the widgets but not the state machine or the
timestamps. It remains useful as a second opinion for rendering.

### R0.4 Scriptable stand-in programs (deterministic, no real apps needed)
Under `rewrite/Menu/Tests/Clients/`, small programs that act like the
programs in QUIRKS.md, each with switches for the quirks:
- `gs-client`: a GNUstep client of the native protocol (main menu, windowless
  mode, Info submenu, menu without Quit, push of changed items, crash in the
  middle of a push, slow answers, unregister after relaunch with a reused
  window id).
- `dbusmenu-client`: exports com.canonical.dbusmenu and registers with the
  AppMenu registrar; switches: late export after the X properties, children
  only on AboutToShow (Electron), layout updates while the menu is open,
  Unity properties only (Chromium style), helper windows, focus juggling
  that sets `_NET_ACTIVE_WINDOW` to 0 for 20 ms.
- `gmenu-client`: exports org.gtk.Menus/org.gtk.Actions (only kept if R0.6
  shows real programs still need that path).
- `toolkit-client`: drives the existing `ToolkitModules/tests` apps (GTK 2,
  GTK 3, GTK 3 GMenu, Qt) through the modules.
- `nomenu-client`: a plain X window with WM_CLASS, a desktop entry and no
  menu; another without desktop entry and without bundle (name from
  `_NET_WM_NAME` / executable).
The existing `ToolkitModules/tests/mock-menu-server.m` and `test-menu-
integration.sh` are reused, not duplicated.

### R0.5 The A/B suite: `rewrite/Menu/Tests/AB/`
A runner that starts a private display (the dummy Xorg or Xvfb used by
`Tests/run-unit.sh`, the window manager, D-Bus), starts the Menu chosen by
`MENU_BINARY` (old or new), runs scenarios and writes one JSON result per
scenario: inspector answers, bar screenshots (crop of the bar at device
scale 1), and timings.
- Scenarios are small shell or ObjC scripts using the stand-in programs:
  one or more per QUIRKS row, plus the 14 scenes of the current bar harness
  (moved into the repo from the session scratch area: GIMP, Terminal and its
  app menu, gedit early and late, xterm, FeatherPad, Chromium, GIMP dialog,
  a switch storm, Menu restart, Quit of a menuless program, the desktop, the
  windowless Terminal from search, a new Terminal window, Chromium again).
- `ab.sh compare` runs every scenario on both binaries and reports
  differences in the menu trees (exact), the bar pixels (exact by default,
  per-scenario tolerance only where a scenario documents why), and timings
  (section "Performance").
- Two tiers: the stand-in tier runs in CI (Debian first, then Arch and
  FreeBSD); the real-program tier (GIMP, Chromium, Firefox, LibreOffice,
  gedit, FeatherPad, Terminal, a Qt and an Electron program where
  installed) runs locally in the chroot and before every slice is merged.

### R0.6 Which protocols real programs use
A short measurement, not a guess: run the real-program tier on the old Menu
with debug logging and record, per program, which importer served it
(native Distributed Objects from GershwinBehaviors.bundle, the toolkit modules,
DBusMenu, org.gtk.Menus). If org.gtk.Menus serves nothing the toolkit
modules do not already cover, the rewrite drops that importer (2,600 lines
today) and QUIRKS.md says so.

### R0.7 Performance baseline
`rewrite/Menu/Tests/Perf/` measures both binaries the same way and keeps
the old Menu's numbers as the bar the rewrite must clear:
- start to bar visible, and start to first app menu;
- focus change to new menu shown (inspector timestamps against the X event
  time), median and 95th percentile over 200 switches, per protocol;
- idle wakeups and CPU ticks over 60 s with 8 programs open (the scenario of
  the earlier hog rounds);
- CPU during a switch storm; resident memory after an hour of the storm
  scenario (growth means a leak);
- X requests per switch (counted with xtrace or an X proxy) and D-Bus
  messages per switch (dbus-monitor count).
Results are JSON; `ab.sh perf` prints old, new and the ratio.

### R0.8 Proof that the net catches what it should (exit gate of phase 0)
A test that never fails proves nothing. For each QUIRKS row whose old code
can be switched off (comment out the workaround, set the retry count to 0,
skip the filter), a subagent builds the old Menu with that one change and
confirms that at least one scenario or unit test turns red; then reverts.
Rows where this is impossible say why (for example a race that the stand-in
cannot force) and get a real-program check instead. Phase 0 is done when
every row has a test, every switchable row has passed this check, and the
A/B suite run old-against-old is clean (no flaky scenario: three runs, same
result).

---

## Phase 1: fix causes before copying workarounds

For each QUIRKS row, before the rewrite copies a workaround, decide whether
the cause can be removed. Each decision is a short note in QUIRKS.md:
cause, the fix at the cause, where it lives (which repository), what it
costs, and whether the old Menu benefits too. A fix in another repository
(GershwinBehaviors.bundle in gershwin-eau-theme, the system defaults in
gershwin-system, the window manager in
gershwin-windowmanager, libs-gui or libs-back) is proposed to the user
before work starts, since those are outside this repository; gershwin-
workspace is never touched.

Candidate fixes at the cause, to be confirmed or rejected with evidence:

1. **Waiting and retrying for menus that arrive late.** Today: retry
   budgets in `AppMenuWidget`, exponential backoff in `DBusMenuImporter`,
   registration retries in `GNUStepMenuImporter`. At the cause: be told
   instead of asking. Native clients (GershwinBehaviors.bundle and the toolkit modules,
   both ours) push their menu, and Menu shows the basic app menu until the
   push arrives, with no timer at all. For DBusMenu, watch the registrar's
   RegisterWindow calls and NameOwnerChanged, and the interface's
   LayoutUpdated, instead of polling. Expected result: no retry timers in
   the rewrite except one documented fallback for DBusMenu programs that
   set properties before exporting (if R0.8 proves such programs exist).

2. **`_NET_ACTIVE_WINDOW` briefly 0, Chromium helper windows.** At the
   cause: the window manager should not publish 0 while focus moves inside
   one program, and should mark helper windows it does not manage. If the
   window manager change is accepted, Menu needs no grace period; if not,
   the grace period lives in exactly one place: the focus model in the
   rewrite treats 0 as "no decision yet" for one frame, and the desktop
   state comes from an explicit signal (a click on the desktop,
   `_NET_SHOWING_DESKTOP`), not from 0.

3. **BadWindow floods.** At the cause: windows that vanish are a normal
   event, not an error. One X connection on one thread selects
   StructureNotify on the windows it tracks, learns about destruction from
   DestroyNotify, and does every round trip inside one error trap; no other
   thread talks to X.

4. **Reused window ids and late unregisters.** At the cause: a menu
   registration is keyed by (window id, client connection, generation), not
   by window id alone. For native clients this is a protocol revision we
   control on both sides (version field in the registration, old clients
   still accepted).

5. **Menus registered under a child window.** At the cause: the toolkit
   module registers the top-level window it maps (ours to change); the
   rewrite resolves foreign registrations to the top-level once, in the
   DBusMenu adapter.

6. **Electron's AboutToShow-only children.** Cannot be fixed at the cause
   (not our program). Kept, but in one place: the DBusMenu adapter asks
   AboutToShow before a submenu opens and before search indexes it; nothing
   else knows about it.

7. **Missing Quit, menuless programs, GIMP's Quit, the Info submenu.** These
   are policies, not bugs. One pure function, `normalizeMenu(model,
   appInfo) -> model`, applies them all, table-tested with one case per
   rule; no source or view has special cases.

8. **Brighter strip, partial redraws.** At the cause: the bar is one opaque
   view that draws its background and its items in one pass, so a partial
   redraw cannot paint half a layer. Optionally, the libs-gui behavior
   (subviews redrawn without their opaque ancestor's background) is fixed
   in libs-gui, proposed separately.

9. **Main thread stalls from Distributed Objects.** At the cause: one
   dedicated thread owns every NSConnection of the native protocol and
   hands finished model values to the main thread; the main thread never
   waits on a connection.

10. **Cache rules for particular programs (GIMP persistence in
    `MenuCacheManager`).** Expected: drop. A model value per registration,
    replaced by the next push, needs no cache policy. Confirm with the perf
    numbers from R0.7.

11. **Strut and bar geometry after screen changes.** At the cause: geometry
    is a pure function of the screen layout and the bar's content width
    (`MenuBarGeometry`/`MenuBarLayout` are already pure and tested: port them
    as they are).

12. **GNUstep menus reach Menu only under the Eau theme.** Found while
    planning the status items: the menu client of GNUstep programs is in
    GershwinBehaviors.bundle, which is meant to load into every program
    through the `GSAppKitUserBundles` default, but no system default sets
    it; only Eau's fallback (`EauEnsureBehaviorsLoaded`) loads the bundle.
    Checked in a test session: TextEdit under Eau starts the menu client,
    under the GNUstep theme it does not, and with
    `-GSAppKitUserBundles '("/System/Library/Bundles/GershwinBehaviors.bundle")'`
    it does again. At the cause: set `GSAppKitUserBundles` in the system's
    global defaults (gershwin-system,
    `Library/Preferences/GlobalDefaults/NSGlobalDomain.plist`); a change in
    another repository, proposed to the user first. Theme fallbacks then
    become a safety net only.
    Tried by hand on the test system with gs-client (Tests/Clients): without
    the default, the GNUstep theme shows no menus; with it, the menus
    arrive, but as About, File, Edit and Quit side by side, while under Eau
    About and Quit sit in an application menu named after the program. The
    shape of the application menu is a second theme dependency: it has to
    come from Menu's own model, never from the theme (the user's decision).
    Done in the old Menu in commit becb6327 (`MenuGatherApplicationMenu`,
    tested in `t_MenuInfoSubmenu`); the rewrite's model does the same. The
    A/B suite checks both themes give the same bar.

Phase 1 is done when every row has a disposition, the fixes at the cause
that need other repositories have the user's answer, and the ones in this
repository (toolkit modules, protocol revision) are implemented with tests
and land in the old Menu too where they help it.

---

## Phase 1 result

Every QUIRKS row has a disposition (QUIRKS.md, last column; the reasons in
`inventory/dispositions-*.md`). Fixes outside `Menu/` and the behavior
choices are in `DECISIONS.md`, each with the fallback the rewrite uses until
the owner answers, so the rewrite does not wait. Refinements of this plan
that phase 1 found, adopted below:

- One X thread owns window tracking, key grabs and key events (the old
  Menu has three X connections: the scanner, the shortcut thread and the
  tracking keyboard). Xlib's error handler is process-wide and shared with
  libs-back, so one handler installed after the backend's drops errors of
  vanished windows and chains the rest.
- The Distributed Objects thread serves the native server's receive port
  too, not only the requests Menu sends; requests run one after another
  with a 2 s bound each.
- D-Bus runs through libdbus's watch, timeout and dispatch-status
  callbacks on the main run loop, never a raw descriptor (that is what made
  the old Menu need its wakeup back-off).
- A burst of focus reports collapses when the X event queue is drained,
  not after a 30 ms timer.
- `MBMenuNode` carries an image, state images and the "shortcut via menu"
  flag (native pushes send all three).
- The toolkit modules are reused from `Menu/ToolkitModules`, outside the
  budget. Media (MPRIS and the native player) is a module of its own, not
  part of the media status item.
- Status items that do not fit go into an overflow item with a menu.
- During the A/B period the instance takeover treats Menu and MenuNext as
  the same program, so two bars never run.

## Phase 2: architecture of the rewrite

Written up as `rewrite/Menu/ARCHITECTURE.md` and reviewed before slice S1.

Principles:
- **Functional core, thin shell.** Decisions are pure functions on value
  types (model, focus facts, bar state); the shell turns X, D-Bus and
  Distributed Objects into events and performs the commands the core
  returns. Most behavior is then tested without X.
- **All state is explicit.** One state machine for the bar (port the
  tested `MenuBarStateMachine`), one for each source's registration
  lifecycle. No flags spread across objects.
- **Threads:** the main thread for AppKit only; one X thread; one
  Distributed Objects thread; D-Bus handled on the main run loop through its
  file descriptor. Every timer is listed in ARCHITECTURE.md with its reason
  and period; a timer not listed there is a bug.
- **One menu model** (`MBMenuNode`: immutable title, key equivalent,
  modifiers, enabled, state, role, children, an opaque activation token)
  for every protocol. Sources produce it, `normalizeMenu` adjusts it, the
  view renders it, search indexes it, shortcuts are grabbed from it.
  Activation goes back through the token to the source.
- **Status items, not "menu extras".** The items on the right of the bar
  use the documented status bar interface (`NSStatusBar`, `NSStatusItem`,
  `NSStatusBarButton`) and its names, implemented clean-room from the
  published documentation (section "Status items" below). Both Menus host
  them through the same library, so A/B comparisons stay fair while the
  items move over one at a time.

Modules and line budgets (code lines as `loc.sh` counts them):

| Module | Does | Budget |
|---|---|---|
| Model | `MBMenuNode`, `normalizeMenu`, menu diff | 600 |
| D-Bus | small typed wrapper on libdbus (calls, signals, variants); raised from 500 after S5: one encoder and decoder for every D-Bus type keeps marshaling out of the sources | 800 |
| Native source | Distributed Objects protocol for GershwinBehaviors.bundle and the toolkit modules | 900 |
| DBusMenu source | registrar, layout, AboutToShow, activation; raised from 1,000 after S5 (with D-Bus 2,105 lines against the old Menu's 3,534) | 1,300 |
| GMenu source | written after all: LibreOffice and sandboxed GTK programs have no other way (R0.6 had looked at programs the toolkit modules reach) | 600 |
| Focus | X thread: active window, pid, class, names, transients, desktop | 700 |
| Bar state | state machine and decisions (port) | 450 |
| Bar UI | window, one opaque bar view, app menu rendering, extras strip, geometry | 1,300 |
| Shortcuts | key grabs from the model, power and media keys | 650 |
| App names | desktop entries, bundles, window properties (port the tested code) | 350 |
| Quit and Force Quit | quit policy, Force Quit panel | 1,100 |
| Search | action search and launcher | 900 |
| System | About This Computer, shutdown and restart, instance takeover, crash handler | 1,200 |
| Status items host | the bar's side of the status bar library: placing, ordering by dragging, preferences; raised from 500 after S14: Command-drag to move and remove, the pane's changes, the folder rescan, the highlight and the slide took 1,051 lines, against 1,871 for the old Menu's extras host without any dragging | 1,050 |
| Status bar library | `Libraries/StatusBar` (libStatusBar, part 1 of "Status items"): the documented NSStatusBar, NSStatusItem and NSStatusBarButton on the toolkit's placeholders, and the host's side; outside MenuNext, like the toolkit modules, but counted here (S11: 534) | 600 |
| Media | media keys, MPRIS, native player, media control for programs; raised from 500 after S9: about 120 lines are interface programs and the old media status item call (GSMediaControl, MediaHub), the old Menu needs 1,453 lines for it | 750 |
| Inspector | read-only interface | 200 |
| Core and wiring | `MBCore` (events in, commands out, between the sources, the bar state and the bar) and `main.m` (starting the threads, carrying out commands); missing from the first table, added after S3 | 1,000 |
| Computer info | `AboutComputerInfo`, compiled from `Menu/` unchanged: model, memory, serial and system name on every supported system and board (QUIRKS Q408-Q416); split from System after S8, whose budget had no room for it | 600 |
| Toolkit modules | reused from `Menu/ToolkitModules` | outside |
| Process table | `ProcessSampler`, `ProcessInfo`, `ProcessHealth` from `Processes/`, shared with Processes.app; the old Menu links them too and its line count leaves them out | outside |
| Total |  | about 14,600 |

A module that goes over its budget by more than 30% is reviewed before it
grows further: either the design is wrong or the budget was.

---

## Phase 3 to 5: build in vertical slices

Each slice: write the module against its unit tests, turn on the A/B
scenarios that belong to it for the new binary, run `ab.sh compare` and
`ab.sh perf`, fix or document every difference, review, commit. A slice is
merged only when its scenarios match the old Menu (or a documented
improvement says why the difference is wanted) and no perf number is worse.

- S1 Bar window, geometry, strut, the status items host (the library of
  section "Status items", already used by the old Menu), inspector.
  (Scenarios: bar background, status item order and widths, screen change,
  multi-monitor, primary monitor.)
- S2 Focus tracking and app names; the basic app menu for every program
  (About, Hide, Quit with Command-Q). (Menuless programs, desktop, helper
  windows, `_NET_ACTIVE_WINDOW` 0, BadWindow.)
- S3 Native source: GNUstep programs and the toolkit modules (GTK 2/3/4,
  Qt). (Registration, push, windowless programs, reused window ids,
  relaunch, crash during push.)
- S4 Menu rendering, keyboard tracking, activation, key equivalents and
  shortcuts. (Menu contents, checkmarks, disabled items, keyboard navigation,
  focus return after a menu closes.)
- S5 DBusMenu source. (Late export, Electron, Chromium, Firefox, layout
  updates while open.)
- S6 `normalizeMenu` policies and Quit: missing Quit, GIMP, the Info
  submenu, quit of menuless programs.
- S7 Search (Command-Space): actions of the current menu, launching
  programs, a running windowless program.
- S8 Force Quit, About This Computer, shutdown/restart/log out, power key,
  lid.
- S9 Media: media keys and MPRIS. Decide in this slice whether MPRIS belongs
  in the media extra rather than in the core.
- S10 Instance takeover, crash handler, watchdog, startup order with the
  window manager.

After S10 the A/B suite runs fully on both; phase 5 is a soak: the rewrite
is the default in the test sessions for two weeks of normal use while the
real-program tier runs daily, and every difference found becomes a scenario.

## Status items (runs alongside phases 1 to 5)

The items on the right of the bar (clock, battery, sound, WLAN, ...) are
today "menu extras": bundles that implement our own `GSMenuExtra`
protocol, with our own context object, ordering keys
(`GSMenuExtraOrder`, `GSMenuExtraEnabled`, `GSMenuExtraPriority`) and
names. All of that was invented here. The documented interface for the
same thing exists: `NSStatusBar`, `NSStatusItem` and `NSStatusBarButton`.
GNUstep's libs-gui declares those classes but only as a placeholder
(`+systemStatusBar` returns nil, and the current members `button`,
`visible`, `behavior` and `autosaveName` are missing), so a GNUstep
program that adds a status item today shows nothing anywhere.

We implement that interface clean-room, from the published documentation
only (never from another implementation's code or headers), keep its names
and semantics, and drop our own protocol.

How our protocol maps onto it:

| Ours | Documented interface |
|---|---|
| `title`, `image`, `customView` | the item's `button` (title, image, subviews) |
| `menu` | the item's `menu` |
| `preferredWidth`, `totalWidthInMenuBar` | `length` (fixed, `NSVariableStatusItemLength`, `NSSquareStatusItemLength`) |
| `isHiddenFromMenuBar` | `visible` |
| `menuExtraWillOpenMenu`, `menuExtraDidCloseMenu` | the menu delegate's `menuWillOpen:`, `menuDidClose:` |
| `GSMenuExtraOrder`, `GSMenuExtraEnabled` | `autosaveName` (keeps position and visibility), dragging items with the modifier key to reorder or remove them, `behavior` |
| context `invalidateWidth`, `invalidatePresentation` | nothing: changing the button or the length lays the bar out again |
| `isCompatibleWithSystem`, `enabledByDefault` | no counterpart: Info.plist keys of the bundle |

The one part without a documented counterpart is how the built-in items get
into Menu: they stay bundles, but a bundle's principal class only creates
its `NSStatusItem` through `[NSStatusBar systemStatusBar]`, like any
program would. Nothing else of ours remains in their interface.

Names: in code, files, directories and defaults the items are status items
(`Menu/StatusItems/`, `StatusItemHost`, the bundles `Clock.bundle` ...).
In the interface people see, "Menu Extras" becomes "Menu Bar Items"
(German "Menüleistensymbole", Japanese updated with it), in Menu and in the
Menu preference pane. The old defaults keys are read once and written as
the `autosaveName` keys, so nobody's order or choice is lost.

Parts:
1. **`Libraries/StatusBar`** (libStatusBar): the interface itself. Adds the
   missing current members to libs-gui's classes and gives them behavior:
   `+systemStatusBar` returns the status bar of the session, items keep
   their state, changes notify the host. Inside Menu the host is Menu
   itself. Unit tests cover every documented member (lengths, visibility,
   autosave, behavior options, menu versus action on click, removal).
2. **The host in both Menus.** The old Menu's `MenuExtraManager` gets an
   adapter that shows status items next to its menu extras (small, tested),
   the rewrite hosts them natively. So every item moved to the documented
   interface runs in both Menus and the A/B suite compares the same code.
3. **Moving the items over, one at a time** (replaces the old phase 6):
   each extra becomes a status item bundle after its unit tests are
   complete per the phase 0 rule, sharing one small base for refresh timers
   and the backends in `Libraries/`. When the last one has moved, the
   `GSMenuExtra` protocol, its context and the extras manager are deleted
   from the old Menu too. Target: 7,700 lines of extras down to about
   4,000, plus about 600 for the library.
4. **Status items of other programs.** A GNUstep program's status items
   should appear in Menu as well: the same library, in a program, sends its
   items' state to Menu over Distributed Objects (the way menus already
   travel) and gets the clicks and menu actions back. The client part must
   not depend on the theme (ground rule "Theme agnostic"): it is built in
   this repository as a small bundle, `Libraries/StatusBar/StatusItems.bundle`,
   that completes libs-gui's placeholder `NSStatusBar` and `NSStatusItem`,
   and every GNUstep program loads it through `GSAppKitUserBundles`, next to
   GershwinBehaviors.bundle. A program that links the library directly gets
   the same code. Without the bundle, `+systemStatusBar` stays nil as in
   plain GNUstep, which programs already handle.
5. **Later, the freedesktop tray** (StatusNotifierItem over D-Bus, used by
   GTK, Qt and Electron programs): Menu can host those items through the
   same host, so all status items look and behave alike. A separate card
   once parts 1 to 3 are done. Done in MenuNext (Phase 6): `MBTrayHost`,
   checked by `t_Tray` and `Tests/Clients/check-tray-client.sh`.
   The older X system tray (XEmbed), the only one Wine offers, is shown
   the same way: `MBXEmbedTray`, checked by `t_XEmbedTray` and
   `Tests/Clients/check-wine-tray.sh`.
   Part 4 is done too (Phase 6): `SBRemoteClient` in the bundle,
   `SBRemoteHost` in the host (both Menus), checked by `t_StatusRemote`
   and `Tests/Clients/check-status-client.sh`; STATUS-ITEMS.md says how.

Upstream: the library fills a gap libs-gui has; once it is proven here, the
clean-room implementation can be offered to GNUstep's libs-gui, which would
remove the library. That is the user's decision.

## Phase 6: finish the status items

Parts 4 and 5 of "Status items", and the deletion of the `GSMenuExtra`
code from the old Menu once nothing uses it.

## Phase 7: switch

Conditions, all required:
- `ab.sh compare` clean on every scenario in both tiers, or each difference
  listed in `rewrite/Menu/DIFFERENCES.md` as an intended improvement;
- every perf number equal or better than the old Menu's;
- two weeks as the default without a new regression;
- CI green on all four systems, zero warnings, every unit suite in
  `Tests/run-unit.sh`.

Then, in one commit each: the rewrite moves to `Menu/`, the old tree moves
to `Menu-legacy/` for one release (still buildable, not installed), and
after that release it is removed. The A/B suite stays, pointed at the
installed Menu, as its regression suite.

Done differently on `rewrite`: the old application was removed outright
(no `Menu-legacy/`), and the rewrite stayed in `rewrite/Menu`, built and
installed as `Menu.app` with the executable `Menu`. `Menu/` keeps only the
parts the two shared, the toolkit modules, the status item icons and the
tests of these, so dev's fixes to them still merge.

---

## A/B setup

- Layout: `rewrite/Menu/` with its own `GNUmakefile` (listed in the top-level
  makefile's library consumers so `gmake install` builds it), `Tests/Unit`,
  `Tests/AB`, `Tests/Clients`, `Tests/Perf`, `Tools/`.
- Installed as `/System/Library/CoreServices/Applications/MenuNext.app`
  with the executable `MenuNext`, so `pgrep -x Menu` and the session's
  supervision keep meaning the old one until the switch.
- Both read the same user defaults domain for user settings (extras order,
  clock format), so a comparison starts from the same settings. The
  rewrite writes no key the old Menu does not know.
- `rewrite/Menu/Tools/menu-ab`: `menu-ab use old|new` stops the running
  Menu (by its pid) and starts the other in the current session; the
  default `MenuImplementation` (old or new) tells the session which to start
  at login (a few lines in gershwin-session, proposed in phase 0).
  `menu-ab compare [scenario...]` and `menu-ab perf` wrap the A/B suite.
- Both claim the same Distributed Objects and D-Bus names and the same bar
  position, so they never run at the same time; the runner always stops one
  before starting the other.

## Working with subagents

- **Who does what.** Inexpensive subagents do the bulk work against
  precise cards: the first pass of the quirk inventory per file group, the
  stand-in programs, A/B scenarios for given rows, the switch-off checks of
  R0.8, porting tested pure code (`MenuBarGeometry`, `MenuBarLayout`,
  `MenuBarStateMachine`, app names, quit policy), unit tests for a module
  whose interface is fixed, extras rewrites in phase 6. I keep the decisions
  and the reviews: the QUIRKS dispositions, phase 1 fixes at the cause,
  ARCHITECTURE.md and the module interfaces, every merge.
- **Card contents.** Each card names the files to read, the QUIRKS rows it
  covers, the interface to implement or the scenario to write, the exact
  commands that prove it done (build with zero warnings, which tests, which
  A/B scenarios), and what not to touch.
- **Review gate.** No subagent commits. I read every diff, rerun its
  commands myself, and commit with the project's commit rules. A card whose
  tests pass but whose diff adds an unlisted timer, a special case outside
  `normalizeMenu` or a source, or a workaround without a QUIRKS row goes
  back.
- **Limits.** At most two agents build at the same time (`-j4` each). Cards
  are independent where possible (one source, one scenario group, one
  extra) so they can run in parallel without touching the same files.
- **Trust.** A subagent's report is checked against the repository before it
  counts; "tests pass" means I ran them.

## Risks

- The stand-in programs may not reproduce a real program's timing. Answer:
  the real-program tier before every merge, and each real-program surprise
  becomes a stand-in switch.
- Fixes in other repositories (window manager, theme, libs-gui) may not be
  accepted or may take time. Answer: every such row also has a fallback in
  one place of the rewrite, used until the fix lands.
- Two Menus double the maintenance for a while. Answer: the old one gets
  fixes only, and every fix adds a scenario, so the rewrite inherits it for
  free.
- The line budget tempts dropping behavior. Answer: the A/B suite decides
  parity, not the line count; budgets trigger a review, not a cut.

## First tasks

| Id | Task | Done when |
|---|---|---|
| R0.1 | AGENT_BRIEF.md and TASKS.md with card template | reviewed |
| R0.2 | QUIRKS.md first pass (file groups in parallel), then merged | every comment hit and behavior commit mapped |
| R0.3 | Inspector in the old Menu (off by default) | unit test, A/B runner can read the state |
| R0.4 | Stand-in programs, first: gs-client, dbusmenu-client, nomenu-client | each quirk switch shown working against the old Menu |
| R0.5 | A/B runner, the 14 harness scenes moved into the repo | old-against-old clean three times |
| R0.6 | Protocol usage of real programs | table in QUIRKS.md |
| R0.7 | Perf baseline of the old Menu | JSON baseline committed |
| R0.8 | Switch-off checks per row | every switchable row turns a test red |
| R1.x | One card per QUIRKS row with a candidate fix at the cause | disposition recorded |
| R2.1 | ARCHITECTURE.md and module interfaces | reviewed before S1 |

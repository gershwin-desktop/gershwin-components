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
### R0.5 A/B runner (cards follow after R0.2)
### R0.6 Protocol usage of real programs
### R0.7 Performance baseline
### R0.8 Switch-off checks

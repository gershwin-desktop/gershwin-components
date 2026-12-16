# Slices of MenuNext

What each slice of ARCHITECTURE.md section 10 brought, how it was checked,
what it decided and what it left open. Lines are counted with
`Tools/loc.sh` (code without comments and blank lines).

## S1: the bar window

MenuNext.app (`rewrite/Menu/GNUmakefile`, installed next to Menu.app)
puts up the empty bar: the window on the primary monitor at the theme's
height and the toolkit's scale, its background and rounded corners drawn
by one opaque view, the dock properties and the strut, the slide-in, and
the inspector answering as `MenuNext`.

Lines: 311 of its own (`Sources`), 534 shared with the old Menu
(`PrimaryMonitor`, `MenuBarGeometry`, `MenuInspector`, compiled from
`Menu/`).

Checked:
- Builds with zero warnings (`Tests/ci-build.sh` builds MenuNext too).
- Pixels: the bar's middle and both corners are the same as the old
  Menu's at scale 1 and 2 (ImageMagick compare on a private display; the
  A/B grab compares the whole bar from S2 on, when both show menus).
- `scenarios/bar-geometry.sh` (new): at the top across the screen, dock,
  sticky, strut, work area, and the same after the screen shrinks and
  grows again; passes on both Menus.
- Scale change through the Display pane's new notification (dev
  46d7e5b2): 1 to 2 and back gives the old Menu's frame, strut and work
  area.

Decided:
- The theme's menu client (GershwinBehaviors) and the defaults domain
  know the menu server by its process name, so MenuNext sets its
  NSProcessInfo name to `Menu` before anything reads the defaults; the
  kernel's name stays `MenuNext`, so `pgrep -x Menu` still means the old
  one.
- Q078, Q080, Q085: under gershwin-windowmanager the work area follows a
  changed strut at once. MenuNext neither clears the strut before moving
  the bar, nor reapplies it five times after mapping, nor lays the bar
  out again 0.5 s after a screen change.
- Q084: no 1 s poll of GSScaleFactor; the Display pane posts
  `io.github.gershwin-desktop.ScaleFactorDidChange`. A `defaults write`
  from a terminal is not noticed until the next screen change.
- The toolkit (libs-gui as Gershwin builds it) switches a window to its
  screen's new factor by itself, keeping the content size in points, and
  may do so after the bar set its frame; a frame given in device pixels
  then came out doubled (3840x88 at scale 2). MenuNext gives the frame
  as the content size in points at the window's present factor, which
  ends right in either order. The old Menu reaches the same result only
  through its 0.5 s second layout.

Left for later slices:
- Status items host: the inspector reports no extras until phase 6.
- Signals and the instance takeover are S10; until then MenuNext must
  not be started on a display where Menu runs.

## S2: focus, bar state and the added menu

MenuNext follows the active window on its own X thread and shows what
the old Menu shows for windows without menus: the system menu alone (a
GNUstep program, nothing in front), the desktop, and the application menu
it adds, named after the program, with Quit. Quit closes the program's
windows the way the old Menu does (WM_DELETE_WINDOW to each window of the
same program, `MenuQuitWindowsToClose`). The system menu stands at the
left with the old title and the old items (Applications and System
Preferences filled from the disk), so the inspector trees are the same;
its commands that belong to later slices only log "not available yet".

Files: `Sources/X/MBXThread`, `MBXFocus`, `MBXErrorTrap`;
`Sources/Core/MBBarState` (port of `MenuBarStateMachine`), `MBCore`,
`MBAppNames`; `Sources/Model/MBMenuNode`; `Sources/BarUI/MBBarMenuView`
(new), `MBBarController`, `MBBarWindow` (changed);
`Sources/System/MBSystemMenu`; `Sources/main.m`; `Tests/Unit` (new).

Lines (`Tools/loc.sh`): 2483 of its own (`Sources`); shared with the old
Menu and compiled from `Menu/`: `PrimaryMonitor` 174, `MenuBarGeometry`
155, `MenuInspector` 264 (all S1), `MenuQuitPolicy` 479 and
`MenuDesktopEntryNames` 162 (new in S2). Against PLAN's budgets:

| Module | Files | Lines | Budget |
|---|---|---|---|
| Model | MBMenuNode | 101 | 600 |
| Focus | MBXThread, MBXFocus, MBXErrorTrap | 798 | 700 (+14%, within the 20% slack) |
| Bar state | MBBarState | 360 | 450 |
| App names | MBAppNames, MenuDesktopEntryNames | 333 | 350 |
| Bar UI | BarUI, PrimaryMonitor, MenuBarGeometry | 704 | 1,300 |
| System | MBSystemMenu | 221 | 1,200 |
| Quit and Force Quit | MenuQuitPolicy (shared) | 479 | 1,100 |
| Inspector | MenuInspector (shared, S1) | 264 | 200 |
| (none) | MBCore 269, main.m 188 | 457 | - |

Checked:
- `gmake` in `rewrite/Menu` and in `Tests/Unit`: zero warnings
  (`sh Tests/ci-build.sh` after a clean, exit 0).
- Unit tests, each `./obj/t_*` in `Tests/Unit`: t_BarState 58 passed,
  t_AppNames 23, t_FocusWindows 62 (five runs in a row, no failure),
  t_XErrorTrap 9; no failures.
- Installed to SYSTEM from the build copy (`gmake install
  GNUSTEP_INSTALLATION_DOMAIN=SYSTEM`); nothing new under `/Local`.
- `AB_DISPLAY=247 AB_ROOT=/tmp/s2ab sh ab.sh compare Menu MenuNext
  nomenu-default nomenu-class nomenu-generic-class nomenu-dialog
  nomenu-desktop-entry nomenu-entry-removed nomenu-helper-windows
  bar-geometry`: every expectation passes on both Menus and every tree
  is the same, but the summary reads "0 steps same, 16 differ
  unexplained, 16 failures", each "pixels differ: size differs". The
  grab is as wide as the bar less the status items the inspector
  reports: the old Menu reports its extras (grab 1417x22), MenuNext has
  none until phase 6 (grab 1910x22). Compared on the common 1417 px,
  all 16 steps are identical to the pixel, and MenuNext's remaining 493
  px are plain bar background (every column equal to an empty column of
  its own bar). So no step differs in what both bars show; the suite
  cannot say so until `menu-inspect same` compares the common width
  while one side reports no extras (or the old Menu runs without
  extras in these scenarios). Not changed here: `Tests/AB` belongs to
  another agent.
- `nomenu-dialog` notes "timeout focusing <dialog> for state addedMenu"
  on MenuNext (about 19 s lost, no failure): MenuNext keeps the main
  window's added menu when its dialog takes focus (Q026, the old
  planner's own rule), so the inspector names the main window, while
  the old Menu names the dialog because its first focus on the main
  window produced no state yet. Same tree, same pixels; the scenario
  waits for the old Menu's inner state, not for what the bar shows.

Covered for the switch-off check (`inventory/switch-off-R0.8-1.md`, rules
no old test caught):
- Q058: override-redirect, unmanaged (no WM_STATE nor _GNUSTEP_WM_ATTR),
  dock and tooltip windows are no program windows; normal, utility,
  dialog and GNUstep windows are; and the X thread reports an
  override-redirect active window as none (t_FocusWindows "program
  windows", "the X thread").
- Q060a: dialog by the DIALOG (and SPLASH) type, WM_TRANSIENT_FOR, the
  MODAL state and the WM_CLASS words; a dialog for the root belongs to
  no window (t_FocusWindows "dialogs").
- Q061b: the desktop by its type, found among the top-level windows, in
  the record (t_FocusWindows "the desktop").
- Q062b: the class table and the "Doc - Program" title rule
  (t_AppNames "the name the bar reports").
- Q066: a mapped window under an unmapped parent is not visible until the
  parent is mapped (t_FocusWindows "visible windows").
- Q067: the start scan leaves out override-redirect, InputOnly and
  unmapped windows (t_FocusWindows "the start scan").

Run the unit tests: `cd rewrite/Menu/Tests/Unit && gmake`, then each
`./obj/t_*` (t_FocusWindows and t_XErrorTrap start a private Xvfb on a
free display between 400 and 799 and stop it again). Never run
`gnustep-tests` there: the GNUmakefile is written by hand.

Decided:
- The naming and quit rules (`MenuQuitPolicy`, `MenuDesktopEntryNames`)
  are compiled from `Menu/` like the S1 files, not ported: each rule
  exists once until the switch. `MBAppNames` only reads the files they
  decide on (make_services' list, the bundles' GSX11WindowClass, desktop
  entries) and keeps them until their signature changes; a directory's
  file names are part of the signature, since an entry removed within
  the second the directory was written leaves its date unchanged (Q278).
- One show step per plan: a later rule of the same event replaces an
  earlier show step, so a switch builds one menu (Q047).
- No waits for menus (Q003, Q004, Q031): a window without menus gets the
  added menu (or the system menu alone) in the same event. The old
  "await" tick sets of t_MenuBarStateMachine and the start-up desktop
  retries (Q424) are dropped with them; their cases became "a window
  whose menus are not there".
- Another window of the program shown: kept only while the program's own
  menus are shown (they are the program's); while the added menu is
  shown, the new window gets its own added menu, so Quit acts on the
  window in front.
- A shown window that goes away (destroyed, or unmapped while another
  window is active) is an event of the planner (`MBBarPlanForWindowGone`,
  Q042): the active window is followed, else the program in front, else
  the system menu alone. The active window unmapped (minimized) is not
  gone: the next active window decides.
- The X thread blocks in poll() on its connection and a wake pipe, drains
  Xlib's queue, then looks once (the burst collapse of Q002 without a
  timer) and posts to the main thread through a pipe the main run loop
  watches in the default, tracking and modal modes, so the bar follows
  focus while a menu or panel is open; `stop` returns as soon as the
  thread leaves poll() (Q059).
- The X error handler is process-wide: errors of the X thread's own
  connection are kept for it (never handed to AppKit's handler, which
  would log or abort), a vanished window on AppKit's connection is
  dropped, everything else is chained (Q049).
- `MBCore` imports AppKit for the Command key constant and the inspector;
  the planner (`MBBarState`) stays Foundation only.
- The system menu is built in S2 so the trees match the old Menu's from
  the first step; its actions for later slices (Search, About, Force
  Quit, Restart, Shut Down, Log Out) log only, Applications open with
  the workspace and System Preferences panes start System Preferences
  with the pane.
- No timer added (section 7 of ARCHITECTURE.md unchanged).
- ARCHITECTURE.md section 6 now says what S1 and S2 built: the titles are
  a transparent horizontal `NSMenuView` subclass inside the opaque bar
  view, which is how the theme draws the old Menu's titles; one view that
  draws the titles itself could not match the pixels.

Left for later slices or the lead:
- The grab width question above (`Tests/AB`, owned elsewhere).
- `MBCore` and `main.m` (457 lines) have no row in PLAN's budget table;
  counted with Bar state that module would be 629 of 450. The lead may
  give the core loop a row or say where it counts.
- Command-Q for the added menu is in the model (`MenuQuitAddedQuitTakesKey`)
  but not grabbed globally (S4); sources of real menus (S3, S5); the Sleep
  item, the Menu Items folder, icons and localized strings of the system
  menu (S8); the instance takeover (S10): until then MenuNext must not be
  started where Menu runs.
- GershwinBehaviors is loaded into MenuNext (seen in its log) because it
  is named `Menu`; harmless now, to be looked at with the native source
  (S3).

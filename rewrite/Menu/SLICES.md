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
- Signals and the instance takeover are S10 (done there: starting one
  Menu ends the other, Q428).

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
  menu (S8); the instance takeover (S10, done there).
- GershwinBehaviors is loaded into MenuNext (seen in its log) because it
  is named `Menu`; harmless now, to be looked at with the native source
  (S3).

## S3: native menus over Distributed Objects

MenuNext serves the old Menu's server name
(`io.github.gershwin-desktop.MenuServer`) on a Distributed Objects thread
of its own and shows the menus GNUstep programs push through
GershwinBehaviors and the toolkit modules: per window, and per program
for programs without windows. The menus become `MBMenuNode` values on the
DO thread, are normalized as the old importer does (About and Quit
gathered in the menu named after the program, Quit moved out of File, the
Info submenu flattened with About <Program>), and reach the main thread as
events. A program's menus replace the added menu when they arrive after
its window came forward; nothing waits for them. Choosing an item sends
the program its path; opening a menu asks the program for fresh states
and for the submenus it fills when used, each request bounded at 2 s.

Files: `Sources/Native/MBDOThread`, `MBNativeSource`,
`Sources/Model/MBNormalizeMenu` (new); `Sources/Model/MBMenuNode` (images,
submenu titles, the diff, states by place and by title),
`Sources/Core/MBCore` (registrations, showing pushed menus, patching
states), `MBAppNames` (`MBProcessName`), `Sources/BarUI/MBBarMenuView`
(images, `MBPatchMenuStates`), `MBBarController`, `Sources/main.m`
(changed); `GNUmakefile`; `Tests/Unit/t_NormalizeMenu`, `t_MenuNode`,
`t_DOThread`, `t_NativeSource` (new); ARCHITECTURE.md section 7 (the
timers below). Compiled from `Menu/` unchanged: `MenuPushGate`,
`MenuProcessLiveness`; `GNUStepMenuIPC.h` shared.

Lines (`Tools/loc.sh -f`, S3 state of the build copy):

| Module | Files | Lines | Budget |
|---|---|---|---|
| Model | MBMenuNode, MBNormalizeMenu | 483 | 600 |
| Native source | MBDOThread, MBNativeSource | 637 (+ MenuPushGate, MenuProcessLiveness shared) | 900 |
| Focus | MBXThread, MBXFocus, MBXErrorTrap | 798 (unchanged) | 700 (+14%, within the 20% slack) |
| Bar state | MBBarState | 360 (unchanged) | 450 |
| App names | MBAppNames, MenuDesktopEntryNames | 372 | 350 (+6%) |
| (none) | MBCore 539, main.m 274 | 813 | - |

Checked:
- `gmake` in `rewrite/Menu` (after `gmake clean`) and in `Tests/Unit`:
  zero warnings.
- Unit tests, each `./obj/t_*` in `Tests/Unit`: t_AppNames 23 passed,
  t_BarState 58, t_DOThread 20, t_FocusWindows 62, t_MenuNode 52,
  t_NativeSource 31, t_NormalizeMenu 67, t_XErrorTrap 9; no failures;
  t_NativeSource, t_DOThread and t_NormalizeMenu three more runs each,
  no failure.
- Installed to SYSTEM from the build copy; nothing new under `/Local`.
- `AB_DISPLAY=248 AB_ROOT=/tmp/s3ab sh ab.sh compare Menu MenuNext
  gs-default gs-change-menu gs-crash gs-file-first gs-info-submenu
  gs-no-quit gs-slow-menu gs-two-windows gs-windowless nomenu-default
  nomenu-class nomenu-generic-class nomenu-dialog nomenu-desktop-entry
  nomenu-entry-removed nomenu-helper-windows`: "16 scenarios, 37 steps
  same, 0 differ by a known bug, 0 differ unexplained, 0 failures", every
  expectation passing on both Menus (twice, before and after the last
  changes). gs-change-menu and gs-file-first pass already: the renamed
  and disabled items come as structure and state pushes, and the empty
  disabled application menu the theme sends is kept disabled, as the old
  Menu does. gs-crash: the bar is back at the system menu 44 to 62 ms
  after the program ended (old Menu about 1.2 to 1.5 s).
- `Tests/Clients/check-gs-client.sh` with `CHECK_DISPLAY=249
  MENU_BINARY=.../MenuNext.app/MenuNext`: 38 passed, 0 failed
  (crashAfterMs: back to the system menu after 66 ms).
  `check-crash-stress.sh` with `RUNS=40`: 2 passed, 0 failed.

Decisions:
- One DO thread for the server and every request to programs; requests
  and replies time out after 2 s both ways. Blocks are queued in the
  default run loop mode only, so a block never runs inside another
  request's wait for its reply (GNUstep's common modes include the reply
  mode). A block that raises is logged; the thread goes on.
- The server name is checked every 30 s and registered again on a fresh
  connection when it no longer leads here (Q105); a failed registration
  is retried at 2, 4, 8, 16, then 30 s (Q106). Both are in ARCHITECTURE.md
  section 7, with the push gate, and the sentence there that no timer
  checks the name server now names this one exception.
- The push gate (Q108) is the old `MenuPushGate`, compiled unchanged, per
  window or per program (0.1 s menus, 0.05 s states), on the DO thread.
- A dead program: its window's DestroyNotify (gs-crash), a failed reply,
  or its pid checked before anything is asked of it (`MenuProcessIsAlive`,
  Q110). A message port does not notice a closed peer by itself (a oneway
  send to it is lost without an error; t_NativeSource showed this), so a
  program without windows that dies while its menus are shown is noticed
  when focus changes (the core checks the pid, S04) or the bar's menu
  opens, not by a poll. QUIRKS Q110 says "connection death"; in practice
  that only comes with traffic.
- GershwinBehaviors loads into MenuNext as into every GNUstep program: it
  registers `MenuClient.<pid>`, starts its own server link thread and
  pushes NSApp's main menu, which MenuNext has none of. MenuNext ignores
  pushes from its own pid and never sends requests to it, so the bar can
  never wait on itself. Its relaunch manager only takes a snapshot (it
  captured another display's old Menu in the logs, as S06 says) and is
  never asked to relaunch; its check for a running Menu looks for the
  process name `Menu`, MenuNext's is `MenuNext`, so a program that
  starts before MenuNext's server may show its own menu until it pushes
  again. Not loading the bundle would need a change to the theme or to
  how MenuNext is started; left as it is.
- No walk from a child window to its top-level window (Q112): the theme
  registers the managed top-level window; gs-two-windows passes.
- The normalization is ported to `MBMenuNode` values (`MBNormalizeMenu`):
  the old code works on NSMenu objects and cannot run on the DO thread.
  Its rules are kept, including the Eau theme's empty disabled
  application menu staying disabled (gs-file-first tree).
- Shown menus are compared as values: only states changed means a patch
  in place, also while a menu is open; a structure change while a menu is
  open waits until it closes, so submenus a toolkit fills when used show
  at the next open (S4 brings the dropdowns).
- The program's own menu is the key of window 0 in the source; the
  registrations remember for each window which client (and pid) pushed,
  and a late unregister from another client is ignored (Q006, Q111).
  Windows asked for their menus once are kept (at most 512) so a window
  without menus is not asked again on every focus.
- `_MENU_APPLICATIONS` is published on the root window, as the old Menu
  does, with the pids of programs that pushed their own menu.
- `blinkMenuTitle:` is accepted and ignored until the title blink (S4).
- The inspector's per-item source note is called only when the inspector
  has it (`respondsToSelector:`), so MenuNext builds against the
  committed inspector and uses the newer one when it lands.
- `nodeWithChildren:` returns the same value for the same items, so a
  normalizing pass that changed nothing hands back what it got.

Left:
- Dropdowns, key equivalents, the title blink, and opening menus
  refreshed by the program (S4); D-Bus menus (S5); the instance takeover
  (S10, done there).
- `MBCore` and `main.m` (813 lines) still have no row in PLAN's budget
  table; App names is 22 lines over its 350 (MBProcessName).

## S4: dropdowns, keyboard, activation and shortcuts

Menus open from the bar and are driven by mouse and keyboard as in the
old Menu: a click opens a dropdown, the arrows move, Return or Space
chooses, Escape closes, and the menu the bar opened closes when tracking
ends. A chosen item goes back to its source through its token (native
now, D-Bus with S5, the system commands of S8 through
`MBSystemCommands`). The key equivalents of the shown menus and Menu's
own shortcuts (Command-Space for the search of S7, Shift-Command-Escape
for Force Quit) are grabbed desktop-wide on the X thread's connection,
made again in one batch when the menus change; a key chosen that way
blinks its bar title for 0.15 s. The power key comes from the X grab and
from the kernel's input devices, both read in the X thread's poll().

Files: `Sources/Core/MBShortcutSet` (the shortcuts of the menus, keysyms,
X masks, lock combinations, the grab diff; pure), `Sources/X/MBXGrabs`
(grabs, the keyboard of an open menu, the power key, key events),
`Sources/X/MBXFocusReturn` (port of `MenuFocusReturn`),
`Sources/BarUI/MBMenuKeyboard` (keys handed to the open menu, the
mouse-up after Return) (new); `Sources/X/MBXThread` (key handler,
MappingNotify, extra descriptors in poll()), `MBXErrorTrap` (refusals by
serial), `Sources/BarUI/MBBarMenuView` (dropdowns built on demand,
one-shot panels), `MBBarController` (closing the dropdown, the title
blink), `Sources/Native/MBNativeSource` (`blinkMenuTitle:`),
`Sources/main.m` (wiring, S8 wiring included) (changed); `GNUmakefile`,
`Tests/Unit/GNUmakefile`; `Tests/Unit/t_ShortcutSet`,
`t_MenuTrackingKeyboard`, `t_MenuFocusReturn`, `t_DropdownBuild`,
`t_XGrabs` (new); `Tests/AB/scenarios/gs-menu-keyboard`, `gs-shortcut`,
`nomenu-quit-key` (new); `Tests/Clients/gs-client` prints `chosen
TITLE` for every item chosen.

Lines (`Tools/loc.sh -f`):

| Module | Files | Lines | Budget |
|---|---|---|---|
| Shortcuts | MBShortcutSet, MBXGrabs, MBMenuKeyboard, MBXFocusReturn | 661 | 650 |
| Focus | MBXFocus, MBXThread, MBXErrorTrap | 868 (798 before S4) | 700 |
| Bar UI | MBBarWindow, MBBarMenuView, MBBarController | 515 | 1,300 |
| Native source | MBDOThread, MBNativeSource | 648 | 900 |
| Core and wiring | MBCore, main.m | 933 | 1,000 |

Checks: `gmake` in rewrite/Menu and Tests/Unit, zero warnings (also
after `gmake clean`); every `./obj/t_*` passes (t_ShortcutSet 40,
t_MenuTrackingKeyboard 8, t_MenuFocusReturn 15, t_DropdownBuild 25,
t_XGrabs 27, and the earlier tools); `ab.sh compare` of the installed
Menu against MenuNext on every gs-*, nomenu-* and bar-geometry scenario
with the three new ones: 20 scenarios, 46 steps same, 0 failures;
`check-gs-client.sh` against MenuNext: 38 passed.

Decisions:
- Shortcuts are taken from the model (`MBMenuNode`), not from NSMenu
  items: one pure function, `MBShortcutsForMenus`, decides for every
  source, and the X side only turns keysyms into keycodes and masks.
- Menu's own desktop shortcuts are the key equivalents of the system
  menu (Search... and Force Quit...), grabbed whatever program is in
  front, and dispatched through the same path as a click on the item.
  One table instead of the old `registerGlobalShortcut` list, and the
  key shown in the menu is always the key that works.
- A program's item is grabbed when it asks for it (`shortcutViaMenu`,
  Q198), when it is the added menu's Quit (Command-Q, as the old Menu),
  or, for a program whose application menus are shown while none of its
  windows has the keyboard, every enabled item (Q223, Q224): its own
  keys cannot reach it then. Disabled items are not grabbed, so a key
  never chooses what the menu shows as unavailable; of two items on one
  combination the first keeps it, as the old walk did.
- A single uppercase letter as key equivalent means Shift, as the
  toolkit draws it; bare and Shift-only keys are grabbed only for the
  function keys (Q238, Q262).
- Command is grabbed as Super and as Alt (Q243), under every lock
  combination (Q251); the masks come from the server's modifier map, read
  again after MappingNotify, when all grabs are made again.
- Grabs are applied as a diff of (keycode, mask) pairs: the same menus
  send no request, a change sends its ungrabs and grabs in one batch and
  one XSync, and refusals are matched to grabs by request serial (Q247,
  Q249, Q250). A refused combination is let go entirely (no half grab).
- A desktop shortcut another program holds is logged once per
  combination instead of an alert (Q228): an alert at login for a key
  the user may never press helps nobody, and a later grab may succeed.
- The keysym of a key equivalent is a small function of its own
  (control characters, Latin-1, names through XStringToKeysym) instead
  of compiling `DBusMenuShortcutParser`: native items carry characters,
  and the D-Bus accelerator strings belong to the DBusMenu source (S5).
- The keyboard of an open menu: the X thread grabs the keyboard on the
  root window when tracking begins and lets go when it ends; keys are
  turned into the characters the theme's menu tracking takes (port of
  `MenuTrackingKeyboard`, Q240) and posted as NSKeyDown events, so the
  toolkit's own navigation runs. Events queued before the ungrab are
  dropped by serial. An item chosen with Return gets the synthetic mouse
  up the old Menu sends (Q241).
- `MenuFocusReturn` is ported (`MBXFocusReturn`, tested) but not wired:
  the keyboard grab never moves the input focus, so closing a bar menu
  needs no focus return. The search box of S7, which takes the focus,
  uses it.
- Dropdowns are built on demand: the bar's NSMenu holds its titles, each
  submenu an `MBDropdownMenu` that makes its items from the nodes in
  `menuNeedsUpdate:`, which GNUstep sends right before it sizes and
  orders the panel front. A switch to a program builds only its titles.
  States patched before a dropdown opened are kept for it; while it is
  open they change its items in place. Menu panels are one-shot (Q097).
  The inspector walks a separate eager copy built from the same nodes,
  so it sees every item without opening anything.
- Tracking's end is handled on the next run loop turn: the toolkit posts
  it with the bar's menu view still on the stack, and closing the
  dropdown or showing held menus there would pull the view away under
  it. The bar closes the dropdown it opened itself (GNUstep leaves a
  first-level dropdown mapped, Q220) and never replaces a menu while one
  is open (Q219).
- The title blink is for every item chosen by a key Menu grabbed and for
  `blinkMenuTitle:` from a program; desktop shortcuts do not blink (their
  menu is not on the bar's titles). 0.15 s, in default, tracking and
  modal modes.
- The power key: XF86PowerOff grabbed with AnyModifier, press and
  release (Q255, Q256), and the input devices of `MBPowerKeyDeviceOpenAll`
  added to the X thread's poll() (`-watchDescriptors:handler:`, at most
  16, dropped when the device goes); both post to
  `MBSystemCommands powerKeyPressed`/`powerKeyReleased` on the main
  thread.
- `nomenu-quit-key` waits for the bar to go back to the system menu
  before it records: the old Menu gets there about a second later than
  MenuNext, which a fixed wait would report as a difference.

Left:
- The search hook: Command-Space reaches `activateNode:` with the token
  `{command: search}` and is logged until S7 brings the search.
- Media keys (PLAN names them under Shortcuts) come with the Media
  module.
- The A/B comparison was run with MenuNext built against the committed
  `Menu/MenuInspector`: the inspector in the working tree adds per-item
  `source` fields, which the installed old Menu does not have yet, so
  every tree differed in that one line otherwise.
- Shortcuts is 11 lines over its 650 and Focus 168 over its 700 (24%,
  MBXThread carries the key and device plumbing); both within 30%.

## S8 (modules): About This Computer, Force Quit and the system commands

The system menu's commands as modules, not yet wired into `main.m`
(lines below): About This Computer, Force Quit (panel; its key comes from
the model with S4), Sleep where the old Menu offers it, Restart, Shut
Down, Log Out, and the power key's short and long press.

Files: `Sources/System/MBSystemCommands` (dispatch, confirmations, the
power actions, the power key timing, the command per system),
`MBSystemHost` (the real system behind it), `MBAboutPanel`,
`MBPowerKeyDevice` (the input devices' power key, for the X thread);
`Sources/Quit/MBForceQuitPanel`, `MBRunningApplications`;
`MBSystemMenu` gained the Sleep item. Compiled unchanged from the old
tree: `AboutComputerInfo`, `MenuPowerKey`, `MenuCloseKey`,
`ProcessHogMonitor`, and `../Processes/ProcessSampler`, `ProcessInfo`,
`ProcessHealth`, as the old Menu does. Tests: `t_SystemCommands`,
`t_PowerKeyDevice`, `t_AboutPanel`, `t_ForceQuitPanel`.

Lines (`Tools/loc.sh`). Budget review (System was at 1668, +39%): the
overrun was AboutComputerInfo, the machine identification the old Menu
does for every supported system and board (Q408-Q416), shared unchanged;
the budget had no room for it, the design is right, so it got a row of
its own (600). The process table lives in `Processes/`, is shared with
Processes.app and left out of the old Menu's count as well, so it counts
as outside, like the toolkit modules. PLAN's total is now about 13,100.

| Module | Files | Lines | Budget |
|---|---|---|---|
| System | MBSystemCommands 316, MBSystemHost 205, MBAboutPanel 361, MBSystemMenu 221 | 1103 | 1,200 (takeover and crash handler, S10, still to come) |
| Computer info | AboutComputerInfo (shared) 565 | 565 | 600 |
| Quit and Force Quit | MBForceQuitPanel 393, MBRunningApplications 38, MenuQuitPolicy (shared, S2) 479, ProcessHogMonitor 145, MenuCloseKey 9 | 1064 | 1,100 |
| Process table | ProcessSampler 377, ProcessInfo 202, ProcessHealth 836 (shared with Processes.app) | 1415 | outside |
| Shortcuts | MBPowerKeyDevice 84, MenuPowerKey (shared) 46 | 130 | 650 |

Checked:
- `gmake` in `rewrite/Menu` (after removing `obj`) and in `Tests/Unit`:
  zero warnings.
- `./obj/t_SystemCommands` 48 passed, `t_PowerKeyDevice` 12,
  `t_AboutPanel` 28, `t_ForceQuitPanel` 28 (both start a private Xvfb);
  the other tools of the directory pass as before.
- Screenshots on a private Xvfb (:249), each panel opened by a scratch
  tool around the old controller and around the new one, with three
  stand-in client windows (TextEdit, Terminal, Preview): under the plain
  GNUstep theme both panels are identical to the pixel; under Eau About
  is identical and Force Quit differs only in the face of the Force Quit
  button (about 100x18 px), which differs as much between two runs of
  the old panel: the theme's default button.
- The real host in a scratch tool with a real X thread and DO thread:
  the programs come from `_NET_CLIENT_LIST`, terminate: reaches a DO
  stand-in and an absent name counts as not asked, a command that ends
  well, fails or is missing, a command still running after 8 s counts as
  done (finished once), and the confirmation runs only once the run loop
  is back in its default mode.

Decided:
- No thread beyond ARCHITECTURE.md section 2. The power command and
  Sleep are NSTasks whose end arrives on the main run loop (the old Menu
  waited on dispatch threads); programs are found on the X thread and
  asked to quit on the DO thread (its 2 s bound per request instead of
  the old 3 s). The Force Quit panel samples the process table on the
  main thread in its 1 s tick (about 2 ms for 60 processes) instead of a
  dispatch queue at 0.7 s and 2 s; its first reading judges memory at
  once, CPU follows after 1 s.
- The input devices' power key gets no thread either: S4's X thread adds
  the descriptors of `MBPowerKeyDeviceOpenAll()` to the poll() it waits
  in, calls `MBPowerKeyDeviceDrain(fd, revents, report)` for each ready
  one and stops polling one for which it returns NO; report posts
  `powerKeyPressed` or `powerKeyReleased` to the main thread, and so does
  its grab of XF86PowerOff (press and release, Q256). A press seen by
  both counts once (MenuPowerKey's phase).
- The device list reads the key bitmap of `/proc/bus/input/devices` from
  its last word, which holds key 0. The old Menu reads it from the first,
  so it misses a power button whose bitmap is `10000000000000 0` (key
  116 in the second word) and in a keyboard's four words reads bit 180
  instead: a bug of the old Menu, tested here
  (`t_PowerKeyDevice`), not copied; it wants a QUIRKS row.
- The confirmation opens when the run loop is back in its default mode
  (`performSelector:afterDelay:0 inModes:` default), which a menu's
  tracking loop and a modal panel are not: the 0.3 s and 0.15 s waits go
  (Q395). Sleep asks nothing, as before.
- A second power action is not started while one runs; the power key's
  long-press check of an earlier press cannot end a later press early.
- The four new timers (power key 5 s, programs quitting 0.5 s up to 30 s,
  2 s after Kill, the 8 s command bound) are in ARCHITECTURE.md section 7.
- Force Quit takes its programs from a source block (the X thread in
  MenuNext), chooses the first row when they arrive, and keeps the
  choice by pid; `MBRunningApplications` replaces the old
  `RunningApplicationList`, which opened an X connection of its own.

Wiring, for the lead, in `Sources/main.m`:
```objc
#import "MBSystemCommands.h"
#import "MBSystemHost.h"

/* in -applicationDidFinishLaunching:, before [self.core start] (the system
   menu asks whether to offer Sleep when it is first built): */
    MBSystemHost *systemHost = [[MBSystemHost alloc] init];
    [MBSystemCommands shared].host = systemHost;

/* after self.doThread is created: */
    systemHost.xThread = self.xThread;
    systemHost.doThread = self.doThread;

/* in -chooseItem:, before the last else: */
    } else if ([MBSystemCommands performCommand:token[@"command"]]) {
        /* About, Force Quit, Sleep and the power commands (S8). */
```
and with S4: the X thread's power key, from the grab and from the
devices, calls `[[MBSystemCommands shared] powerKeyPressed]` and
`powerKeyReleased` on the main thread.

Left:
- Wiring (above): done with S4.  The A/B scenario force-quit.sh, about-panel and
  power-dialog-after-menu (Tests/AB belongs to another card).
- `AboutComputerInfo` (shared) reads the X server's vendor through an X
  connection it opens and closes on the main thread while the panel
  opens; the one X connection rule would want the vendor from the X
  thread or AppKit's connection, a change in `Menu/`.
- `ProcessInfo` needs `ProcessHealth` (836 lines) only for
  `ProcessStateDescription`; moving that function would take the file
  out of both Menus (a change in `Processes/`).
- The lid (PLAN S8 names it) is not on this card: the old Menu's
  `EnergyDisplaySleepFollower` from libEnergyBackend would be started by
  main.m as there.
- Strings stay English until MenuNext has its Localizable.strings.

## S5 (modules): D-Bus and the DBusMenu source

DBusMenu programs (`com.canonical.dbusmenu` with the registrar
`com.canonical.AppMenu.Registrar`) get their menus into MenuNext as in
the old Menu, without polling, as modules not yet wired into `main.m`
(lines below).

Files: `Sources/DBus/MBDBus` (a typed libdbus wrapper on the main run
loop: watch, timeout and dispatch-status callbacks; calls bound to 2 s
with a reply block; signal matches; exported objects; values decoded to
Foundation and encoded by signature), `MBDBusMenuSource` (the registrar,
reading menus, signals, activation, the X properties), and its pure
parts `MBDBusMenuLayout` (GetLayout to MBMenuNode, holes,
ItemsPropertiesUpdated, title paths), `MBDBusShortcut` (shortcut
properties and accelerator strings) and `MBDBusRegistry` (registrations
by window, owner and generation). `GNUmakefile` links `-ldbus-1` on every
system, and `-lintl` on the BSDs (the GTK key label lookup). Tests:
`t_DBusShortcut`, `t_DBusMenuLayout`, `t_DBusRegistry`, and the live
`t_DBusMenuSource` (a private Xvfb, a private dbus-daemon and
`Tests/Clients/dbusmenu-client` in every mode).

Lines (`Tools/loc.sh`). The old Menu's D-Bus files count 3534; these
2105.

| Module | Files | Lines | Budget |
|---|---|---|---|
| D-Bus | MBDBus 788 | 788 | 500 (+58%) |
| DBusMenu source | MBDBusMenuSource 607, MBDBusMenuLayout 322, MBDBusShortcut 232, MBDBusRegistry 156 | 1317 | 1,000 (+32%) |

Budget review: the wrapper is over because it encodes and decodes every
D-Bus type by signature (containers, dictionaries, variants with type
checks), so the source has no marshaling of its own and S8 or Media can
call any D-Bus method with an array of Foundation values; the run loop
side (watches, timeouts, dispatch outside dispatch, a lost bus as a
state) is about 250 of it. Proposed: D-Bus 800, DBusMenu source 1,300; accepted by the lead, PLAN updated (total about 13,700).

Checked:
- `gmake -j2` in `rewrite/Menu` and `gmake -j1` in `Tests/Unit`: zero
  warnings.
- `./obj/t_DBusShortcut` 39 passed, `t_DBusMenuLayout` 38,
  `t_DBusRegistry` 20, `t_DBusMenuSource` 41 (four runs); the other tools
  of the directory pass as before (`t_AboutPanel` with the session's
  `FONTCONFIG_FILE`).
- Trees: `MB_DBUS_TREES=DIR ./obj/t_DBusMenuSource` writes each mode's
  menus, named "Dbusmenu Client" and passed through
  `MBNormalizeProgramMenu`, in the inspector's keys. Against the old
  Menu's inspector trees (`ab.sh run --old` of dbusmenu-default,
  -children, -late-export-600, -late-export-3000, -layout-update before
  and after, -no-quit, -props-only on :247) they are equal except for
  S6's policy: the old Menu titles the moved Quit "Quit Dbusmenu Client"
  (Q285) and adds an application menu with Quit to a program without one
  (no-quit, Q266).

Decided:
- No timer for LayoutUpdated: a signal during a read marks the
  registration stale and one read follows; a signal whose revision equals
  the one read is skipped. One timer: the late export retry (0.2, 0.4,
  0.8, 1.6, 3.2 s, Q155), since exporting sends nothing on the bus; a
  well-known name gaining an owner rereads its waiting windows at once.
  Both are in ARCHITECTURE.md sections 4 and 7.
- Holes (submenus without children) are filled when the menu is read,
  AboutToShow then GetLayout for each once (Q156), so search and the
  keys see whole menus; `aboutToShow:forWindow:` repeats it when a
  submenu opens and posts the changed menu.
- Activation sends Event "clicked" for the id held; an id the program
  renumbered is found by the item's title path (Q162). The old Menu read
  the whole layout again before every click; clicks while a read runs
  wait for it (at most 4).
- Control becomes Command in the source, as the old Menu shows D-Bus
  keys; D-Bus leaves with a key are `shortcutViaMenu` (Menu's grab sends
  the click).
- A registration from another client for a window that has one posts
  Unregister for the first (reused window ids, Q151); a late
  UnregisterWindow of the first touches nothing. A unique name leaving
  the bus posts ClientGone (Q161). Registrations are bounded (1024, the
  oldest go, Q161).
- The bus is a private connection on the main thread, as ARCHITECTURE.md
  section 2 says; no bus (Q146) means no source, not an exit.
- Bugs of the old Menu fixed here, each tested:
  - A literal underscore (`__` in a label) is lost: displayLabel removes
    every `_` (`Menu/DBusMenuLayout.m`, `displayLabel:`).
  - Latin-1 key names in a shortcut array give the wrong key: the keysym
    is masked with 0x7F, so `eacute` becomes `i`
    (`Menu/DBusMenuShortcutParser.m`, `parseShortcutArray:`).
  - Control-plus (Zoom In) loses its key: the array is joined with `+`
    and split again (`parseShortcutArray:`, `parseKeyCombo:`); the
    string `Ctrl++` loses it as well.
  - An unknown key name gives a shortcut on its first letter
    (`normalizeKeyName:`, last lines).
  - toggle-type and toggle-state are ignored, so checkboxes and radio
    items show no mark (`Menu/DBusMenuParser.m`,
    `createMenuItemFromLayoutItem:`).
  - AboutToShow is remembered by item id alone, so another program's
    submenu with the same id is not asked once
    (`Menu/DBusSubmenuManager.m`, `menuWillOpen:`).

Wiring, for the lead, in `Sources/main.m`:
```objc
#import "MBDBus.h"
#import "MBDBusMenuSource.h"

@property (nonatomic, strong) MBDBus *dbus;
@property (nonatomic, strong) MBDBusMenuSource *dbusSource;

/* in -applicationDidFinishLaunching:, after [self.xThread start]: */
    self.dbus = [MBDBus sessionBus];
    if (self.dbus != nil) {
        self.dbus.runLoopModes = MBRunLoopModes();
        [self.dbus start];
        self.dbusSource = [[MBDBusMenuSource alloc] initWithBus:self.dbus];
        self.dbusSource.runLoopModes = MBRunLoopModes();
        self.dbusSource.xCommand = ^(void (^command)(Display *display)) {
            [weakThread perform:command];
        };
        self.dbusSource.delegate = self;
        [self.dbusSource start];
    }

- (void)dbusMenuSource:(MBDBusMenuSource *)source didReceive:(MBDBusMenuEvent *)event
{
    (void)source;
    switch (event.kind) {
        case MBDBusMenuEventMenu:
            [self.core registerMenu:event.menu forWindow:event.window client:event.client
                                pid:event.pid source:@"dbusmenu"];
            break;
        case MBDBusMenuEventUnregister:
            [self.core unregisterWindow:event.window client:event.client pid:event.pid];
            break;
        case MBDBusMenuEventClientGone:
            [self.core forgetClient:event.client];
            break;
    }
}

/* in -core:requestMenuForWindow:pid:, next to the native source: */
    [self.dbusSource requestMenuForWindow:window];

/* in -xThreadReportedWindowGone:, before the core: */
    [self.dbusSource windowGone:window];

/* in -activateNode:, before the last else: */
    } else if (token[@"dbus"] != nil) {
        unsigned long window = 0;
        [self.core shownClient:&window];
        NSEvent *event = [NSApp currentEvent];
        [self.dbusSource activate:node forWindow:window
                        timestamp:(uint32_t)llround([event timestamp] * 1000)];
```
and with S4's dropdowns: when the NSMenu built for a node whose token
has "dbus" opens (its delegate's `menuWillOpen:`), call
`[self.dbusSource aboutToShow:node forWindow:window]`; the refreshed
menu comes back as a Menu event and the core's diff updates the open
menu.

In `MBCore`: a DBusMenu root carries the layout root's label, normally
empty, as its title; `-menusOf:title:` should give it the program's name
(`step.name` of `-showProgramMenus:state:name:`, from `nameForRecord`)
before `MBNormalizeProgramMenu`, so the application menu is gathered
under it as in the old Menu (`[registration.menu nodeWithTitle:name]`
when `[registration.menu.title length] == 0`). A native registration for
the same window wins over a DBusMenu one (Q100): `registerMenu:` keeps
an existing registration whose source is not "dbusmenu" when the new
one's is.

Left:
- Wiring (above), the S6 Quit title and the added Quit menu, and the
  chromium scenario of PLAN S5 (a real program, Tests/AB belongs to
  another card).
- The A/B scenarios dbusmenu-* against MenuNext once wired.

## S6: menu policies and Quit

The D-Bus source of S5 is wired into `main.m` and `MBCore`, and every rule
the old Menu applied to a program's menus before showing them is now in
`MBNormalizeMenu`, applied to each registration's value for the window
shown: a native program's menus through the importer's rules of S3, a
DBusMenu program's as they came, then the old `MenuQuitController` rules
for the window's record. A menu without Quit gets the application menu
named after the program with "Quit <Name>" (Q266), Command-Q unless a
terminal has menus of its own (Q273); a Quit in a first menu that is not
named after the program (GIMP's File) moves into such a menu as "Quit
<Name>" with its own token and key (Q285); GNUstep programs, terminals
for the move, and windows nothing names get neither (Q272-Q275). The
added Quit closes the windows of the program its token names
(`MBQuitAction`).

Files: `Sources/Quit/MBQuitAction` (new: the added Quit's close requests,
moved out of `main.m`); `Sources/Model/MBNormalizeMenu`
(`MBNormalizeMenuForBar`, `MBApplyQuitPolicy`, `MBAddedApplicationMenu`,
`MBMenusHaveQuit`), `Sources/Core/MBCore` (the shown window's record and
the policy, Q100), `Sources/main.m` (D-Bus wiring),
`Sources/BarUI/MBBarMenuView` (`MBDropdownWillOpenNotification`), the
GNUmakefiles (changed); `Tests/Unit/t_QuitAction` (new),
`t_NormalizeMenu` (five new sets); `Tests/Clients/nomenu-client`
(`--ignore-close`); `Tests/AB/scenarios/gs-quit-key`,
`nomenu-quit-unanswered`, `dbusmenu-quit-key`, `dbusmenu-no-quit-key`
(new); ARCHITECTURE.md section 7 (why quitting has no timer).

Lines (`Tools/loc.sh -f`, the S6 state of the build copy, before S7's
search joined `main.m`):

| Module | Files | Lines | Budget |
|---|---|---|---|
| Model | MBMenuNode 290, MBNormalizeMenu 278 | 568 (483 before) | 600 |
| Quit and Force Quit | MBQuitAction 36, MBForceQuitPanel 393, MBRunningApplications 38, MenuQuitPolicy 479, ProcessHogMonitor 145, MenuCloseKey 9 | 1100 | 1,100 |
| Core and wiring | MBCore 550, main.m 413 | 963 (933 before) | 1,000 |
| Bar UI | MBBarWindow, MBBarMenuView, MBBarController | 521 (515 before) | 1,300 |

Checked:
- `gmake -j2` in `rewrite/Menu` and `gmake -j1` in `Tests/Unit`, both
  after `gmake clean`: zero warnings.
- Every `./obj/t_*` in `Tests/Unit` passes: t_NormalizeMenu 104 (67
  before), t_QuitAction 10 (private Xvfb, stand-in windows), and the
  others as before (t_AboutPanel 28, t_AppNames 23, t_BarState 58,
  t_DBusMenuLayout 38, t_DBusMenuSource 41, t_DBusRegistry 20,
  t_DBusShortcut 39, t_DOThread 20, t_DropdownBuild 25, t_FocusWindows 62,
  t_ForceQuitPanel 28, t_MenuFocusReturn 15, t_MenuNode 52,
  t_MenuTrackingKeyboard 8, t_NativeSource 31, t_PowerKeyDevice 12,
  t_ShortcutSet 40, t_SystemCommands 48, t_XErrorTrap 9, t_XGrabs 27).
- Installed to SYSTEM from the build copy; nothing new under `/Local`.
- `ab.sh compare` of the installed Menu against MenuNext on every
  scenario of `scenarios/` (all gs-*, nomenu-*, dbusmenu-*, bar-geometry
  and the four new ones): "33 scenarios, 77 steps same, 0 differ by a
  known bug, 0 differ unexplained, 0 failures". An earlier run had one
  gs-crash failure on MenuNext (the bar still on the crashed program's
  menus after 36 s); five runs since, in the full compare and alone, put
  the bar back after 49 to 61 ms, and the cause was not found.
- `ab.sh compare --real gimp quit-menuless xterm chromium`: every expect
  holds on both; GIMP's tree is the same ("Quit GIMP" in the menu named
  after it), its grab differs only where GIMP's own window lay over the
  bar right of the titles; chromium differs only by the old Menu's bugs
  S12 (Zoom In loses Control-plus) and S14 (no check mark), which the
  real tier has no mark for.

Decided:
- The policies run in the order of the old Menu: the importer's rules
  (gather, Quit out of File, Info flattened) only for native menus, the
  bar's rules (`MenuQuitController`) for every window's menus, none for
  a program's own menus without a window (the old Menu had no window
  record there). Running the importer's rules on D-Bus menus as well
  would gather loose items and move Quit without renaming it.
- An untitled DBusMenu root keeps the old parser's title "App Menu" (the
  bar's own menu, never drawn; the inspector reports it), so the trees
  compare equal; S5's suggestion to name it after the program made every
  dbusmenu tree differ in that line.
- The program for the policies is named as the added menu names it
  (`nameForRecord`: the Dock's name, else the tidied class), as the old
  `MenuQuitController` did; the moved and the added Quit say "Quit
  <Name>".
- The added Quit closes the windows of the program in its token (Q282,
  Q284), never re-reading `_NET_ACTIVE_WINDOW`: a key pressed while the
  focus moves, or just after another program came forward, closes only
  that program's windows. The old Menu read the active window and did
  nothing when another program was in front.
- Quitting has no escalation and no timer (ARCHITECTURE.md section 7):
  the program's own Quit goes over its protocol (DO bound 2 s, D-Bus call
  timeout 2 s), the added Quit asks once with WM_DELETE_WINDOW and never
  kills (Q281); a program that does not answer stays until Force Quit
  (`nomenu-quit-unanswered`, both Menus alike). The old Menu sends TERM
  after a wait only during the power actions (S8).
- A DBusMenu registration never replaces a native one for the same window
  (Q100).
- A dropdown about to open posts `MBDropdownWillOpenNotification` with its
  node; for a D-Bus node `main.m` sends AboutToShow, and the refreshed
  menu comes back as a menu event (held while the menu is open, Q219).
- Q252 (Command-Space never taken by a program) needs nothing here: S4's
  `MBShortcutsForMenus` collects the desktop's keys first.

Old Menu bug, for a QUIRKS row (not checked against a running program):
- The moved Quit is renamed in the program's own NSMenuItem ("Quit
  GIMP"), and the state answer of a validation is matched by title, so a
  toolkit-module program's later enabled or check state for its Quit
  never reaches the moved item (`Menu/MenuQuitController.m`,
  `applicationMenuItemMovingQuitForWindow:`, with
  `GNUStepMenuImporter.m`, `applyEnabledStatesFromFlatArray:toMenu:`).
  MenuNext applies states to the source's value before the policy.

Left:
- The "to write" tests of QUIRKS Q102 and Q157 are t_NormalizeMenu's sets
  "a program without Quit gets the added menu" and "the bar of each
  source"; Q266, Q268, Q271-Q275 and Q285 have cases there too. The rows
  are the lead's to update.
- The real tier's gimp grab and chromium trees above.
- Quit and Force Quit is at its budget (1,100); Force Quit's growth or a
  QUIRKS fix there needs a review.

## S9 (module): Media

The media keys and the media players work in MenuNext as the Media
module. Volume up and down (unmuting first), mute, microphone mute,
brightness up and down, and on the BSDs the WLAN and RFKill keys go to
the old Menu's backends (SoundBackend, the backlight backends, the BSD
network backend), created and used one at a time on a queue of their own,
never on the main, X or DO thread (Q338, Q339); a key pressed while the
sound devices are still probed waits for the probe. Play, Pause, Stop,
Next and Previous (new: the old Menu grabs none of them; Play sends
PlayPause) go to the current player of the hub. The hub lists the MPRIS
players of the session bus (on `MBDBus`, no thread, no poll: ListNames in
full at start and when a signal comes from a sender no read has seen,
NameOwnerChanged and PropertiesChanged in between, Q344-Q353) and the
native player over Distributed Objects (asked on the DO thread at start,
on GSMediaControl's `refresh`, which Player sends at start, and on the
player's `stateDidChange` push; gone when its connection dies, Q355-Q358),
and serves GSMediaControl under `io.github.gershwin-desktop.MediaControl`.
The executable exports `MediaHub`, `MediaPlayerEntry` and
`MediaHubChangedNotification`, so the old Menu's `Media.gsmenuextra`
shows MenuNext's players unchanged once the status items host loads it.

Files: `Sources/Media/MBMediaKeys`, `MBMPRIS`, `MBMediaHub` (new);
`Sources/X/MBXGrabs` (the hardware keys: every keycode whose first
keysym is asked for, with any modifier, ahead of the menu key handling;
the keysym at the pressed level when that is asked for too, so a
play/pause key gives Pause with Shift); `Sources/Native/MBDOThread`
(serves several names: the native protocol's and GSMediaControl's, each
with its own registration and name check); `Sources/DBus/MBDBus.m` (small
addition for MPRIS: AddMatch is a bounded call whose refusal is logged,
Q347, Q348, instead of `dbus_bus_add_match` without an error);
`Sources/main.m`, `GNUmakefile`, `Tests/Unit/GNUmakefile`,
`Tests/Clients/GNUmakefile` (wiring); `Tests/Unit/t_MediaKeys`,
`t_MediaHub` (new), `t_XGrabs` (set "the media keys");
`Tests/Clients/mpris-client.c`, `native-player/` (new stand-ins, in its
README); ARCHITECTURE.md section 2 (the fourth thread, the DO thread's
media connections). The backlight backends are compiled from `Menu/`.

Wiring in `main.m`: after the X thread's key handler is set, `MBMediaKeys`
is created (its queue starts probing) and the X thread grabs its keysyms;
after the native source starts, `MBMPRIS` on the session bus (when there
is one) and `MBMediaHub` with Player's service name start, and the media
keys' transport block sends to the hub; `grabsPressedHardwareKey:` hands
each key to `MBMediaKeys`.

Lines (`Tools/loc.sh -f`):

| Module | Files | Lines | Budget |
|---|---|---|---|
| Media | MBMediaKeys 160, MBMPRIS 240, MBMediaHub 329 | 729 | 500 (650 with 30 %) |
| shared, outside | BacklightBackend 27, SysfsBacklightBackend 104, FreeBSDBacklightBackend 59, WsconsBacklightBackend 78 | 268 | - |
| X, Native, D-Bus growth | MBXGrabs +47, MBDOThread +16, MBDBus +7 | 70 | their own |

Media is 79 lines over the budget with its margin. About 120 lines are the
interface others hold Menu to: GSMediaControl's twelve methods for
programs, and `MediaHub`/`MediaPlayerEntry` for the old status item. The
old Menu needs 1,453 for the same (MediaKeyController 142, MediaHub 532,
MPRISMediaController 779).

Checked:
- `gmake -j2` in `rewrite/Menu`, `gmake -j1` in `Tests/Unit` and in
  `Tests/Clients`, after `gmake clean`: zero warnings.
- `Tests/Unit`: t_MediaKeys 33 (the rules; volume, mute, microphone,
  brightness and radio keys against stand-in backends; a slow probe; no
  devices), t_MediaHub 66 (the rules; on a private dbus-daemon:
  mpris-client players appearing, changing, odd types, invalidated
  properties, commands, picking; native-player over DO: subscription,
  push, death, a player without `subscribeWatcher:`; a GSMediaControl
  client through `GSMediaControlProxy`; the installed `Media.gsmenuextra`
  loaded against the hub on a private Xvfb, its menu naming the player and
  its Next reaching it; a lost bus), t_XGrabs 35, and the others as before.
- Installed to SYSTEM from the build copy (S9 state, without S7's
  search); nothing new under `/Local`; `nm -D` shows the exported
  `MediaHub` symbols. On `:248` (`Tests/AB/session.sh`, MenuNext with a
  stand-in `SoundBackendCreateDefault` preloaded that logs and makes no
  sound): `xdotool key XF86AudioPlay` and `XF86AudioNext` reached
  mpris-client (`command PlayPause`, `command Next`); with native-player
  running (`-announce YES`, as Player asks for a refresh) Play and Pause
  reached it (`command playPause`, `command pause`) and it was subscribed
  to the media control name; volume up, up, down, mute and microphone
  mute gave 0.5625, 0.625, 0.5625, muted, input muted.

Decided:
- MPRIS lives in Menu's core as the Media module, not in the media status
  item: GSMediaControl must be served to programs (Whisper, Player's
  remote, scripts) whether a status item shows (Q337), and the keys work
  without the item.
- The native player is told to push to GSMediaControl's name (by name,
  Q357), so a subscription survives a Menu restart and no second name is
  registered.
- The hub's DO methods only read atomic snapshots or queue work: the
  connection serves requests while it waits for a reply, so nothing
  blocks the DO thread or reenters the main thread's state.
- A lost session bus empties the MPRIS list; there is no reconnect (the
  old Menu retried every second, Q350), as for the DBusMenu source.
- The hub posts `MediaHubChangedNotification` only when the list or the
  current player changed (Q361).

Old Menu bugs, for QUIRKS rows:
- A restarted Player is never subscribed again: `_subscribed` is reset
  only on shutdown, so after Player quits and starts the old Menu falls
  back to its 2 s poll (`Menu/MediaHub.m`, `subscribeToNativePlayer:`,
  `pollNativePlayer`).
- Only one keycode per XF86 keysym is grabbed (`XKeysymToKeycode`), so a
  keyboard with the key on another keycode (play is on three in the evdev
  map) is not heard (`Menu/X11ShortcutManager.m`, `registerXF86Key`).
- PropertiesChanged's invalidated list is ignored, so a player that names
  a change without its value shows the old state until the 5 s poll
  (`Menu/MPRISMediaController.m`, `handlePropertiesChanged`).
- The hub is the DO root of its name and answers every method, `-shutdown`
  too, so any program of the session can stop it (`Menu/MediaHub.m`,
  `registerService`).
- Play, Pause, Stop, Next and Previous keys do nothing although the media
  status item says a media key presses play/pause (`MediaExtra.m`).
- Q339's disposition says a key before the probe ends does nothing; the
  old serial queue keeps it until the probe ends
  (`Menu/MediaKeyController.m`), which MenuNext keeps.

Left:
- The budget (above): the lead decides whether Media's budget grows or
  the old status item's names move to the status items host.
- The live volume check used a preloaded stand-in kept outside the tree;
  a stand-in sound backend in `Tests/Clients` would make it repeatable.
- The old status item in a running MenuNext waits for the status items
  host; it was checked in-process by t_MediaHub.
- No reconnect after a lost session bus (Q350).

## S7: search

Command-Space opens the search box under the bar's left end, as in the
old Menu: the actions of the shown menus (a DBusMenu program's empty
submenus are asked with AboutToShow first), then, with fewer than three
menu results, the programs (applications of the Applications folders,
desktop entries, commands on PATH) or the entries of a folder for a path,
and the files `mdfind` finds. Up and Down move, Return chooses, Escape
closes; the box closes when another window takes the focus. A program's
action goes back through its token and the keyboard returns to the
window that had it (`MBXFocusReturn`, X thread); an application, folder
or file opens with `gopen`, a desktop entry or command runs in a process
of its own (`NSTask`, nothing waits for it, Q393), and a program that
already runs without a window comes forward with its menus (Q016,
`MenuRequestApplicationActivation`).

Files: `Sources/Search/MBSearchIndex` (pure: the menu entries, ranking,
programs, paths, files, the rows with their separators, Up and Down, the
scan of the program folders), `Sources/Search/MBSearchPanel` (the box, its
keys, the results list, focus loss, the file search, launching) (new);
`Sources/main.m` (the `{command: search}` hook, `{open:}` and `{run:}`
tokens, the grabs while the box is open), `GNUmakefile` (also compiles
the old `ActionSearchFocus.m` and `MenuApplicationActivation.m`),
`Tests/Unit/GNUmakefile` (changed); `Tests/Unit/t_SearchIndex`,
`t_SearchPanel`, `Tests/AB/scenarios/gs-search-action`, `search-launch`
(new); ARCHITECTURE.md section 7 (the file search's 0.15 s and the
0.05 s settle replace the 0.1 s row).

Lines (`Tools/loc.sh -f`):

| Module | Files | Lines | Budget |
|---|---|---|---|
| Search | MBSearchIndex 26 + 321, MBSearchPanel 22 + 542; shared with the old Menu: ActionSearchFocus 27, MenuApplicationActivation 63 | 911 (1,001 with the shared files) | 900 (+30 %: 1,170) |
| Core and wiring | MBCore 37 + 513, main.m 464 | 1,014 | 1,000 |

Checked:
- `gmake -j2` in `rewrite/Menu` after `gmake clean`, and `gmake -j1` in
  `Tests/Unit`: zero warnings.
- Every `./obj/t_*` passes: t_SearchIndex 49, t_SearchPanel 38 (private
  Xvfb, scale 1 in the argument domain), the others as in S6.
- The same query ("Open", gs-client in front) under both Menus on :247:
  the same layout (box and list 393 wide at x 8, the list hung under the
  box, File ▷ Open... highlighted with its key, the separator between
  the top-level menus and between the groups, the Run results below).
  Differences, each an old Menu bug: the old list also has
  "⌘ ▷ Applications ▷ Developer ▷ Zeal" (it shows the results of "Ope",
  one key behind), which moves its key column right; it lists /bin/open
  and /bin/openssl after /usr/bin/open and /usr/bin/openssl (the same
  files through PATH folders that are links of each other; MenuNext keeps
  the first of a name).
- Installed to SYSTEM from the build copy; nothing new under `/Local`.
  `ab.sh compare` of the installed Menu against the build copy's MenuNext
  binary (the same build, md5 8e2c2519; the installed one was replaced
  by another build during an earlier run) on gs-search-action,
  search-launch and every gs-* scenario: "14 scenarios, 36 steps same, 0
  differ by a known bug, 0 differ unexplained, 0 failures"; the old Menu
  XFAILs "the box and its results closed" in gs-search-action (S25).
- search-launch puts its command into the first folder of Menu's PATH
  (the GNUstep user tools folder of the account running the suite) and
  removes it, and the folder if it made it, when it ends.

Decided:
- The results list is the theme's popped-up NSMenu, as in the old Menu;
  the box is a borderless NSWindow at status level typed as a dock
  window, made anew at every opening (a box kept between openings kept
  its last width).
- The query is read from the field editor, so the results always belong
  to the text shown.
- Programs are scanned when the box opens (no 30 s cache): an
  application, then a desktop entry whose name no application has, then a
  command that no entry runs; commands by name, the first PATH folder
  wins. Desktop entries are new: the old Menu offered applications and
  commands only.
- `{run: argv}` is a new token for desktop entries and commands; Exec
  field codes are dropped, quoting and escapes honored.
- The box keeps only Menu's own key grabs while it is open (Q318), and
  closes when a dropdown of the bar opens.

Old Menu bugs, for QUIRKS rows (seen on :247 unless noted):
- S25: Return pressed within about 0.3 s of the last key chooses the
  result and closes the box, then the box comes back with the query
  selected and stays up (16 s and more) until the focus moves. Trigger:
  a quick typist, or `xdotool type` then Return (gs-search-action, marked
  `bug S25`; with 0.3 s before Return it does not happen). Old code,
  likely (not traced): the 0.15 s search timer or the deferred re-focus
  of the field running after the box closed
  (`Menu/ActionSearch.m`, the debounce around :889-926 and the re-focus
  retries around :493-506).
- The results are one key behind: "Open" shows the results of "Ope".
  `controlTextDidChange:` reads the field's `stringValue`, which is not
  yet updated (`Menu/ActionSearch.m` around :1345).
- Commands found in two PATH folders that are the same (/bin and
  /usr/bin on a merged /usr) are listed twice
  (`addRunAndGoToResultsForQuery:`).
- Launching a command calls `-[NSWorkspace launchApplication:]` with its
  name first; with no Workspace running, GNUstep starts the Workspace
  application, whose desktop then appears (search-launch records the tree
  only for that reason), and Menu waits for it (`Menu/ActionSearch.m`
  around :1286-1293).
- The box never carries `_NET_WM_WINDOW_TYPE_DOCK`: it is created with
  `defer:YES` and the type is set before an X window exists (xprop on
  the open box: not found).
- A separator follows the first menu result whatever its top-level menu
  is (`previousTopLevelMenu` is not set for the first row,
  `showResultsMenuWithHighlight:` around :1092-1123), and the top-level
  name is cut at the first space.
- The box keeps its width between openings and never narrows; at scale 2
  it grows by a pixel per key (a 1 px tolerance against device pixels,
  around :1180).
- "/usr/" offers /usr itself instead of its entries
  (`completionsForPathQuery:`).

Left:
- S25 has its QUIRKS row.
- Programs are scanned on the main thread at every opening (a few
  thousand file checks on a full PATH); if that shows in the open time
  it can move to the opening's idle time or keep a short cache.
- Core and wiring is 14 lines over its 1,000 (the search hook, the
  `{open:}` and `{run:}` tokens and the AboutToShow walk in main.m).

## S11: status items, the library and the host

The documented status bar interface works. `Libraries/StatusBar`
(libStatusBar) completes the toolkit's placeholder classes from the
description in `STATUS-ITEMS.md`: at load it replaces the class method
`+[NSStatusBar systemStatusBar]` (the toolkit's answers nil) with one that
answers the session's bar, a private `NSStatusBar` subclass whose
`-statusItemWithLength:` makes private `NSStatusItem` subclasses. Those
keep every member themselves (`button`, `visible` with key-value
observing, `behavior`, `autosaveName`, `length` with the two constants,
`menu`, `view`, `statusBar`) and forward the deprecated ones (`title`,
`attributedTitle`, `image`, `alternateImage`, `enabled`, `toolTip`,
`target`, `action`) to the button, a private `NSStatusBarButton` subclass
whose every change of look is the item's change. A change posts
`SBStatusBarDidChangeNotification`; `StatusBarHost.h` is the host's side
(the items, saved names and places, the click, removal by the person).
`StatusItem Visible <name>` and `StatusItem Position <name>` are written
together and synchronized at once (Q384); an item made or renamed under a
saved name gets its visibility back.

MenuNext hosts the items natively (`Sources/StatusItems`): the strip at
the bar's right end is a horizontal menu view of its own (`MBBarMenuView`
with a cell per item as wide as the item's `length`), so the theme draws
the items exactly as it draws the bar's titles and as the old Menu drew
its extras; built afresh on every change (Q013), never while one of its
menus is open (Q378), an item's menu hanging off its entry while the strip
shows it and taken off, its supermenu cleared, before the next build
(Q372; the toolkit's `setSubmenu:nil` leaves the supermenu set). Order:
the saved places, a new item left of the others with its place saved at
once, so the order holds at the next start; before anything is saved the
bundles' `GSMenuExtraPriority` gives the first order (Q392). Hidden and
zero-length items take no room (Q373). The titles keep their room: when
the bar is full the leftmost items fold into one overflow item whose menu
offers them, `visible` staying YES (Q374, the old `MenuBarLayout` rule,
compiled from `Menu/`). The strip's menus take the keyboard like the
titles' (`MBMenuKeyboard`). Bundles come from `Library/StatusItems` of
the System, Local and User domains (nested folders three deep, each real
folder once, Q369; one per identifier, the first domain wins, Q383);
loading and the principal class's `-init` run in one `@try` (Q364). Items
made while a bundle loads are named after it (`<identifier>`, then
`<identifier> Item-2`; a program's own items are `Item-<n>`). The old
`GSMenuExtraOrder` and `GSMenuExtraEnabled` are read once from the old
Menu's domain and written as the status items' keys (an empty list hides
all, Q368; a list naming no installed item is ignored, Q371; the old
identifier's `menuextra` becomes `statusitem`). A `GSMenuExtraEnabled` on
the command line (the A/B suite's `'()'`) limits the items for that run
only and is never saved.

The Clock is the first item moved: `StatusItems/Clock` builds
`Clock.bundle` (identifier `io.github.gershwin-desktop.statusitem.clock`),
installed to `/System/Library/StatusItems` under a temporary name and
renamed into place (Q436). Its principal class makes its item through
`[NSStatusBar systemStatusBar]` and nothing else of Menu's: it imports
`StatusBar.h` and links no library of ours. The time is `%H:%M` at a
fixed width (the widest time and 16 points, as the old extra's 8 plus the
bar's padding), changed by a timer on the next minute (ARCHITECTURE
"Timers": Clock); the menu (date, World Clock, Open Date and Time
Preferences...) is built once, the date and the world clock filled when
they open (Q390). The world clock's list is the old extra's
`WorldClockList.m`, compiled from `Menu/MenuExtras/ClockExtra`. The
sources stay in `rewrite/Menu/StatusItems/Clock` until the old Menu's
adapter loads the bundle; then they move to `Menu/StatusItems/Clock` and
the old `Clock.gsmenuextra` goes.

Files: `Libraries/StatusBar/` (new: `StatusBar.h`, `StatusBarHost.h`,
`SBStatusItemPrivate.h`, `SBStatusBar.m`, `SBStatusItem.m`, `GNUmakefile`,
`Tests/GNUmakefile`, `Tests/t_StatusBar.m`); `Sources/StatusItems/`
(new: `MBStatusItemsLayout`, the pure rules; `MBStatusItemsHost`, strip,
bundles, tracking, inspector); `StatusItems/Clock/` (new);
`Sources/BarUI/MBBarController` (the trailing view: asked for its width
with the titles' widths, placed at the old margin, the titles get the
rest), `MBBarWindow.h` (comment); `Sources/main.m` (the host after the
menu keyboard, the keyboard on its tracking, the inspector's `extras`);
`GNUmakefile` (host, libStatusBar, the Clock bundle's build and
install); `Tests/Unit/GNUmakefile`, `t_StatusItemsLayout`,
`t_StatusItemsHost` (new); `Tests/AB/scenarios/status-items.sh` (new);
`Tests/run-unit.sh` (suite `Libraries/StatusBar/Tests x
build=Libraries/StatusBar`).

Lines (`Tools/loc.sh -f`):

| Module | Files | Lines | Budget |
|---|---|---|---|
| Status bar library | SBStatusBar 172, SBStatusItem 310, StatusBar.h 17, StatusBarHost.h 18, SBStatusItemPrivate.h 17 | 534 | 600 |
| Status items host | MBStatusItemsHost 508 + 12, MBStatusItemsLayout 97 + 7 | 624 | 500 (650 with 30 %) |
| Clock status item (part 3) | ClockStatusItem 148 | 148 | the extras' 4,000 |
| shared, outside | MenuBarLayout 58, WorldClockList 95 | 153 | - |
| Bar UI, wiring growth | MBBarController +35 (.m) +4 (.h), main.m +12 | 51 | their own |

Checked:
- `gmake` in `Libraries/StatusBar` and its `Tests`, `gmake -j2` in
  `rewrite/Menu` (with the Clock bundle), `gmake -j1` in `Tests/Unit`,
  each after `gmake clean`: zero warnings.
- `t_StatusBar` 70 (the system bar, lengths, the button, visibility and
  its observers, the autosave name and what it keeps, the host's name
  scope, behavior and removal by the person, menu versus action, removal
  by the program; on a private X server, also through
  `Tests/run-unit.sh Libraries/StatusBar/Tests`); `t_StatusItemsLayout`
  25 (order, overflow, moving the old keys, the session's list);
  `t_StatusItemsHost` 39 (private Xvfb: the Clock bundle loaded once and
  shown with its menu, rebuilt twice without the supermenu trap, widths,
  hidden and zero-length items, order and saved places, a click, overflow,
  no rebuild while a strip menu tracks, the session's list, the old keys
  moved once); every other tool of `Tests/Unit` passes as before.
- libStatusBar and MenuNext (with Clock.bundle) installed to SYSTEM from
  the build copy; nothing under `/Local`. On `:251` (`Tests/AB/session.sh`,
  `AB_EXTRAS=1`): the clock shows at the bar's right end; a click opens
  its menu (date, World Clock, Open Date and Time Preferences...), a
  second click and Escape close it; Down, Up and Right move through it and
  open the world clock with the keyboard; the time moved from 15:51 to
  15:54 on the minutes. Screenshots with gs-client in front, with and
  without the status items (`-GSMenuExtraEnabled '()'`): the bar left of
  the strip (x < 1848 of 1920) is the same to the pixel, the 229
  differing pixels are all the clock's. The clock's 64 px against the old
  Menu's Clock extra at the same minute: the same to the pixel.
- `ab.sh compare` of `status-items`: every expect holds on both sides
  (clock shown, shown again after a restart, same order after a restart);
  the start step differs only by the tree's `"source"` key, which every
  scenario shows against the installed old Menu (gs-quit-key too).

Decided:
- The strip is a menu view of its own, not items drawn by the bar view:
  the theme then draws each item as a title of the bar (the rule "theme
  agnostic"), the keyboard and the dropdown follow the titles' code, and
  the pixels are the old extras'. Widths come from a cell per item, never
  from the theme's width hook (Q388). This departs from the dispositions
  of Q372 and Q385 (menus popped, the bar view drawing the items): the
  menus are attached, but only to the strip that shows them, and taken
  off before every build. `-popUpStatusItemMenu:` pops the menu at the
  item (not tried on a display: no item of ours asks for it).
- Items of a bundle are named after its identifier while it loads
  (`SBStatusBarSetNameScope`), so several bundles in one Menu keep their
  places apart; `STATUS-ITEMS.md` "Automatic name" holds for programs.
- The old keys are read from the old Menu's domain
  (`io.github.gershwin-desktop.Menu`): MenuNext's own domain is
  `io.github.gershwin-desktop.MenuNext` (GNUstep names the domain after
  the bundle identifier, not the process name `main.m` sets), so the
  rewrite's settings are not the old Menu's yet (ARCHITECTURE section 9
  says they are; to settle at the switch). S12 settled it: MenuNext's
  identifier is now the old Menu's.
- No timer of the host; the clock's minute timer is the one of
  ARCHITECTURE "Timers".

Old Menu bugs, for QUIRKS rows:
- A `GSMenuExtraEnabled` list given on the command line is saved as the
  person's choice: `loadEnabledPreference` reads the argument domain,
  adds the extras enabled by default and writes the result to the saved
  set (`Menu/MenuExtraManager.m`), so after one A/B run with `'()'` the
  account shows only the notifications and media items.

What the old Menu's adapter needs (part 2, on dev):
- Link libStatusBar (`-lStatusBar`, header `StatusBar/StatusBarHost.h`)
  and load the bundles of `Library/StatusItems` like its extras, each
  principal class created between `SBStatusBarSetNameScope(identifier)`
  and `SBStatusBarSetNameScope(nil)`.
- On `SBStatusBarDidChangeNotification`, rebuild the extras view's items
  of the status items from `SBStatusBarItems([NSStatusBar
  systemStatusBar])`: title, image and tool tip from `item.button`,
  enabled from `isEnabled` and `appearsDisabled`, the item's `menu` as
  the submenu (taken off with `setSubmenu:nil` and `setSupermenu:nil`
  before the rebuild), otherwise an action that calls
  `SBStatusItemSendAction(item, 1)`; widths through its
  `proposedTitleWidth` provider from `SBStatusItemRequestedWidth` (the
  whole item); `isVisible` for hidden.
- Order the status items with its extras by `StatusItem Position`
  (`SBStatusItemSavedPosition`), report them in `inspectorExtras`, and
  leave out `Clock.gsmenuextra` while the Clock status item is loaded
  (the old identifier maps by `menuextra` -> `statusitem`).

Left:
- Ordering and removing items by dragging with Command (STATUS-ITEMS.md
  "Reordering and removing") and the distributed notification of a
  change from the pane (Q377, Q382 rescan) are not in this slice.
- The highlight tint of item images (Q363) and the slide of the strip
  (Q386) are not ported; the clock has neither image nor slide.
- The host is 124 lines over its 500, within the 30 % margin.
- Programs' items (part 4) and the old Menu's adapter (above).

## S10: takeover, crash handler, start and exit

One bar per display. A starting MenuNext ends the Menu that holds the
display's bar selection (`_MENU_S<screen>`) when it is the same program:
the same executable, or `Menu.app/Menu` and `MenuNext.app/MenuNext` in
any folder, both ways, so the A/B period never shows two bars (Q428). An
executable whose file was replaced by an install (`(deleted)`) still
counts. The old one gets TERM, then 0.1 s steps up to 5 s until it is
gone, then KILL; a program of another name that holds the selection is
never signalled. MenuNext takes the selection on an early connection in
`main()`, the X thread moves it to its own connection (which it reads) and
closes the early one; when another Menu takes the selection, the
SelectionClear makes MenuNext quit (ICCCM), within 3 s.

TERM and INT reach the run loop through a pipe watched in the default,
event tracking and modal panel modes, so a quit does not wait for an open
menu (Q430); a quit has 3 s (alarm), a second signal ends at once. Both
signals are blocked from the start of `main()` until that handler is in
place: the toolkit's backend installs a TERM handler that runs
`terminate:` inside the signal handler, and a TERM while starting (the
session's restarted copy taking over) aborted with a corrupt heap. HUP
and PIPE are ignored (Q429). The exit closes in order (Q427, Q431): in
`applicationWillTerminate:` the X thread stops, which ends the power
key's reading, and its closed connection releases the key grabs and the
selection; the status items, which have nothing to close yet, would go
before it. Timers run in all three modes
(`MBRunLoopModes`, Q435; the slide-in timer and the system host's timers
use it now). No Dock icon (`GSSuppressAppIcon`, Q437).

The crash handler is the first thing `main()` does (Q434): SEGV, BUS,
FPE, ILL, ABRT and TRAP on an alternate stack write the signal, code,
pid and a backtrace with async-signal-safe calls to `MENU_CRASH_LOG` or
`/tmp/Menu.app.crash.log` (the old Menu's file and format of lines), then
the signal is raised again so the process dies by it and the core limit,
raised to the hard limit, gives a core. The log is opened without
following a link and only when it belongs to the user. Uncaught
exceptions are logged with their stack and abort.

Files: `Sources/System/MBLifecycle` (signals, run loop modes, the quit
bound, the watch on the X thread), `Sources/System/MBTakeover` (whether
and whom to end, the selection, its move to the X thread, its loss),
`Sources/System/MBCrashHandler` (new); `Sources/main.m` (crash handler,
signals and takeover before anything, `MBLifecycleWatch` before the X
thread starts, `applicationWillTerminate:`), `Sources/X/MBXThread`
(`otherEvents`, the events no one else handles, for SelectionClear),
`Sources/BarUI/MBBarController.m`, `Sources/System/MBSystemHost.m` (the
shared modes), `GNUmakefile` (`-lexecinfo` on the BSDs),
`Tests/Unit/GNUmakefile` (changed); `Tests/Unit/t_Takeover`,
`t_CrashHandler`, `t_Lifecycle`, `Tests/AB/scenarios/takeover` (new);
ARCHITECTURE.md section 7 (the 3 s quit bound).

Lines (`Tools/loc.sh -f`, header and implementation):

| Module | Files | Lines | Budget |
|---|---|---|---|
| System | MBSystemCommands 316, MBSystemHost 202, MBAboutPanel 361, MBSystemMenu 227, MBLifecycle 128, MBCrashHandler 147, MBTakeover 166 | 1,547 | 1,200 (+30 %: 1,560) |

Checked:
- `gmake -j2` in `rewrite/Menu` and `gmake -j1` in `Tests/Unit` in a
  fresh copy: zero warnings. Every `./obj/t_*` passes: t_Takeover 30
  (stand-in Menus that are copies of the tool on a private Xvfb: Menu and
  MenuNext both ways, a foreign owner, another program never signalled, a
  program that ignores TERM killed after 5 s), t_CrashHandler 16 (signals,
  a null pointer, a stack overflow, an exception, the planted link),
  t_Lifecycle 11 (timers in the tracking and modal modes, TERM in tracking
  mode, a second TERM, TERM held while starting, the 3 s bound).
- Installed to SYSTEM (md5 8cc4cb3a), nothing under `/Local`, on :249
  with gs-client: the old Menu started while MenuNext runs, MenuNext
  quits ("another Menu took over this display") and the old Menu shows
  gs-client's menus without a focus change; MenuNext started while the
  old Menu runs ends it in about 0.7 s and shows the menus; MenuNext over
  MenuNext, and over a MenuNext whose binary was reinstalled meanwhile,
  the same. One bar each time. HUP and a closed stdout (`| true`) leave it
  running; TERM with a dropdown open ends it in 14 ms.
- `kill -SEGV` of MenuNext under gershwin-session: the report is in
  `/tmp/Menu.app.crash.log` with the backtrace, and the session restarts
  it after about 5 s (the kernel writing a 65 MB core in the session's
  folder).
- `ab.sh compare` of the installed Menu against the installed MenuNext:
  takeover 4 of 4 expects on both sides; gs-crash on both sides (bar back
  in 1,442 ms old, 48 ms new); menu-restart (real) both expects on both
  sides, GIMP's menus back without a focus change on both. In one of two
  menu-restart runs MenuNext's "before" step (ahead of the restart) was
  recorded with Terminal in front after 42 s; the run after was clean.
  Every step "differs" at the inspector's `source` line, which the
  installed old Menu does not report.
- gs-crash 20 times through `ab.sh run` on :249: 20 pass (bar back in
  41-54 ms). A variant that crashes the client 10 ms after it pushes a
  changed menu once left the dead window's menus on the bar for 35 s
  (about 40 more runs of variants passed). Not settled; the suspects, both
  in Core and the X thread rather than here: a push held by the push gate
  and offered 0.1 s after the client was forgotten registers the dead
  window again, or the window manager's `_NET_ACTIVE_WINDOW` still naming
  the destroyed window is trusted after its DestroyNotify (Q057).

Old Menu bugs, for QUIRKS rows:
- A crash never ends by its signal: `menuFatalSignalHandler`
  (`Menu/CrashHandler.m`) raises the signal while it is blocked
  (SA_RESETHAND without SA_NODEFER) and then calls `_exit(128 + sig)`, so
  the status is exit 139 and there is never a core, though the log says
  core dumps are enabled.
- `/tmp/Menu.app.crash.log` is opened with `O_CREAT | O_APPEND`, following
  links and without an owner check (`MenuInstallCrashHandlers`): another
  user can plant a link and Menu appends to its target at each start. The
  descriptor is not close-on-exec and goes into every program Menu starts.
- TERM while starting (after the backend is loaded, before
  `MenuApplication finishLaunching` installs Menu's handlers) runs the
  backend's handler, which calls `terminate:` in signal context: a heap
  corruption abort or a quit from inside the handler.
- The bar selection is held on a connection nobody reads
  (`MenuTakeOverDisplay`, `main.m`), so Menu never sees SelectionClear: two
  Menus started at once both run.
- The alternate signal stack is set on the main thread only (MenuNext
  too, for now): a stack overflow on another thread writes no report.

What the old Menu needs (on dev):
- `MenuPreviousInstanceToTerminate` (`Menu/MenuInstanceTakeover.m`)
  compares the executable path with its own; it should also take
  `Menu.app/Menu` and `MenuNext.app/MenuNext` in any folder as the same
  program (as `MBTakeoverSameProgram`), with `t_MenuInstanceTakeover`
  cases. Without it MenuNext still gives one bar both ways, because
  MenuNext quits on SelectionClear; with it the old Menu ends MenuNext
  instead of waiting for it to go.
- Quitting on SelectionClear would make the old Menu safe against two
  starts at once.

Left:
- Alternate signal stacks for the other threads.
- The core of a crash is the size of the process (65 MB) and delays the
  restart by about 5 s; whether to cap `RLIMIT_CORE` is the session's
  call.
- The gs-crash variant above.

## S13: status items WLAN, media, notifications, build monitor

The last four old extras run as status items in MenuNext, each a bundle
in `StatusItems/<Name>` built and installed (to
`/System/Library/StatusItems`) by rewrite/Menu's GNUmakefile like the
Clock. Each principal class makes its item through `[NSStatusBar
systemStatusBar]`, imports `StatusBar.h` and keeps the old extra's
identifier with `menuextra` replaced by `statusitem`, its
`GSMenuExtraPriority`, its user-visible strings (the old localization
keys, so the old `.lproj` tables apply once MenuNext has them) and its
defaults keys (`GWNotificationsDoNotDisturb`,
`GWNotificationsHideAutomatically`, `BuildMonitor.repos`,
`BuildMonitor.token`).

- WLAN (`WLAN.bundle`): the old menu and icons on libNetworkBackend
  (NextBSD, BSD and NetworkManager backends chosen as before), every
  backend call on a serial queue of the item, never on the thread that
  draws the bar. The list of networks follows `WLANMenuListPolicy.m`,
  compiled unchanged from `Menu/MenuExtras/WLANExtra`; a read every 10 s
  while shown and one at each opening (the menu shows the last read and
  the opening's read lands in the icon and the next opening). Joining a
  locked network asks `wlanauth`, built from the old extra's sources into
  the bundle's Resources. The captive portal check and the portal page
  opened once per network are kept.
- Media (`Media.bundle`): no MPRIS client of its own. It finds the hub
  of the program that loads it by name at run time (`MediaHub`
  `+sharedHub` and `MediaHubChangedNotification`, which MenuNext's
  `MBMediaHub` provides since S9 and the old Menu's `MediaHub` has), so
  the same bundle works in both Menus. The hub is asked for at each use:
  MenuNext starts its hub after the status items load. No player: a zero
  length (no room, visibility left as the person set it). The icon is
  what the player does (play, pause, stop symbols); a command's expected
  state shows until the player confirms it or 2 s pass. Menu: now
  playing, Pause or Play, Next, Previous, Stop, and the players with a
  tick when there are two or more.
- Notifications (`Notifications.bundle`): the D-Bus server
  (`org.freedesktop.Notifications`) and the stack of bubbles are the old
  extra's files compiled unchanged (`NotificationCenter`,
  `NotificationBus`, `NotificationPresenter`, `NotificationText`,
  `NotificationIcon`, `NotificationActivator`, `NotificationStackLayout`,
  `NotificationShape`); the item is the bell (drawn in the theme's
  control text color, struck through for Do Not Disturb) and its menu
  (Do Not Disturb, Hide Automatically, the last ten summaries, Clear
  History). When the name is taken by another server, the menu says
  "Notifications Are Not Shown" and why.
- Build monitor (`BuildMonitor.bundle`): the GitHub Actions state of the
  watched repositories (curl, as before, the token through curl's
  standard input), the icon failed > could not check > running > passed
  as the old `iconName`, the menu with a mark per repository opening its
  Actions page, Refresh Now and Choose Repositories... (the settings
  panel). `BuildMonitorRuns.m` holds the pure rules (newest run per
  workflow, the poll interval within GitHub's hourly limit, the icon,
  the repository list), Foundation only. Polls only while the item is
  shown and something is watched.

Shared (`StatusItems/Shared`): `StatusItemRefresh` (a timer that runs
only while the item is shown and fires at once when it is shown again,
on key-value observing of `visible`), the icon lookup in the bundle, and
the "Open %@ Preferences..." item. Written as a small base of this card's
own because S12's base was not committed yet; `Shared.make` compiles it
into each bundle under bundle-prefixed class names (`-D` renames), so
two bundles never load two classes of one name. Unified with S12's in
S12 (the one base, extended there).
Icons are the old Menu's SVGs (`Menu/Resources/Icons`), rendered by the
bundle's build as the old Menu does (svgconvert and `Menu/Tools/tiffpages`,
two-page TIFFs); no raster is committed.

Files: `StatusItems/Shared/` (new: `StatusItemRefresh.h`,
`StatusItemRefresh.m`, `Shared.make`); `StatusItems/WLAN/`,
`StatusItems/Media/`, `StatusItems/Notifications/`,
`StatusItems/BuildMonitor/` (new: `GNUmakefile`, `<Name>Info.plist`,
`<Name>StatusItem.m`; `BuildMonitorRuns.h/.m`); `GNUmakefile`
(`STATUS_ITEMS`); `Tests/Unit/GNUmakefile`, `t_WLANStatusItem`,
`t_MediaStatusItem`, `t_NotificationsStatusItem`,
`t_BuildMonitorStatusItem` (new); `Tests/AB/scenarios/status-items.sh`
(the four items).

Lines (`Tools/loc.sh -f`):

| Item | Files | Lines | Old |
|---|---|---|---|
| WLAN | WLANStatusItem 521 | 521 | 886 (WLANExtra 734, wlanauth 128, policy 24) |
| Media | MediaStatusItem 209 | 209 | 255 |
| Notifications | NotificationsStatusItem 210 | 210 | 1,877 (NotificationsExtra 243, server and bubbles 1,634) |
| Build monitor | BuildMonitorStatusItem 327, BuildMonitorRuns 66 + 5 | 398 | 623 |
| Shared base | StatusItemRefresh 109 + 10 | 119 | - |
| shared, outside (compiled unchanged from `Menu/`) | notification server and bubbles 1,634, wlanauth 128, WLANMenuListPolicy 24 | 1,786 | - |

The four in this tree: 1,338 (1,457 with the shared base), against the
old 3,641; with the old files they compile unchanged, 3,243 - over the
card's 2,700 if those count. They are the server, the bubbles and the
password helper, kept as they are on purpose (the card's "pure old files
compiled unchanged"); written anew they would not be shorter.

Checked:
- `gmake` in `Libraries/StatusBar` and its `Tests`, `gmake -j2` in
  `rewrite/Menu` after `gmake clean` (the five bundles), `gmake -j1` in
  `Tests/Unit`: zero warnings.
- `t_WLANStatusItem` 29 (stand-in backend: bundle and icons, icon per
  signal and lock, the old menu in each state, actions on the item's
  queue, an empty scan keeps the list, refresh only while shown),
  `t_MediaStatusItem` 21 (private bus, MenuNext's hub started after the
  item, `Tests/Clients` mpris-client players: no player, one, two with
  ticks, commands reaching the player, the players quitting),
  `t_NotificationsStatusItem` 18 (private bus, gdbus: the server, a
  bubble, CloseNotification, the history and its cut, Do Not Disturb
  kept and holding bubbles back, Clear History, a second server leaving
  the name), `t_BuildMonitorStatusItem` 31 (the rules on recorded GitHub
  answers, rate limits, poll intervals, the menu and icons per state,
  curl's answer read back); `t_StatusBar` 70; every other tool of
  `Tests/Unit` as before, except `t_StatusItemsHost` "a bundle already
  loaded is not loaded again" (37 of 38), which counts every bundle
  installed in `/System/Library/StatusItems` and so fails once any item
  but the Clock is installed (S12's or these): the test, not the host.
- The old tests of the files compiled unchanged, built from `Menu/` in
  the copy: `t_WLANMenuListPolicy` 6, `t_NotificationCenter` 29,
  `t_NotificationBus` 7, `t_NotificationText` 6, `t_NotificationIcon` 7,
  `t_NotificationStackLayout` 15, `t_NotificationShape` 5;
  `t_MPRISMediaController` 24 and `t_MediaHub` 44 (the old hub the item
  also works with), MenuNext's `t_MediaHub` 66.
- MenuNext installed to SYSTEM from the build copy; nothing new under
  `/Local`. On `:255` (`Tests/AB/session.sh`, `AB_EXTRAS=1`), with
  screenshots: the build monitor (the ten default repositories checked
  on GitHub, marks and Refresh Now), the bell (Do Not Disturb, Hide
  Automatically, No Recent Notifications) and WLAN show and their menus
  open on a click; a Notify sent with gdbus (no notify-send in the
  chroot) shows its bubble below the bar's right end; the media item
  appears with mpris-client playing (play symbol; menu "A Track - One",
  Pause, Next, Previous, Stop) and turns to the pause symbol when the
  client says Paused. WLAN in the chroot: NetworkManager's nmcli is
  there but no NetworkManager runs, so the item shows WLAN off (struck
  through) and its menu "WLAN: Off" and Turn WLAN On, as the old extra
  does there.
- `ab.sh run --new` and `--old` of `status-items`: every expect holds on
  both (the three items shown, Notify answered, no media item without a
  player, shown with one, gone after it quits).

Decided:
- The notification server belongs in the item's bundle, not the core.
  Server, bubbles and bell are one feature and nothing else in the core
  uses them; the host loads every installed bundle whether or not its
  item is shown, so hiding the bell does not stop notifications (unlike
  media keys, where the core needs the hub, S9); the server keeps its
  own D-Bus connection and thread, so a busy bar never holds up a Notify
  (MenuNext's `MBDBus` runs on the main thread); and the old Menu's
  adapter can load the same bundle. Removing the bundle removes the
  server, which is what removing the item should mean.
- Media uses the program's hub, never a client of its own (the card);
  found by name so that one bundle serves both Menus.
- The old Build Monitor has no connection to Build.app: it only asks
  GitHub with curl and opens pages through the Workspace (Distributed
  Objects). Kept as it is; nothing to connect.
- A menu filled in `menuNeedsUpdate:` fills once at a time: GNUstep's
  `NSMenu` answers any change of an item already in the menu with
  `-update`, which asks the delegate again (endless recursion otherwise).

Timers (rows for ARCHITECTURE "Timers"):
- Media expected state: 2 s, once per command; the state a command asked
  for shows until the player confirms it (Media item).
- WLAN own network: 5 s after Create Network..., 3 s after Stop Network,
  once; the access point needs a moment before a read shows it (WLAN item).
- Build monitor check: the "Status item refresh" timer at the poll
  interval (at least 60 s, the repositories within GitHub's hourly
  limit), only while shown and watching (Build monitor item).
- Notification expiry (per bubble, the notification's timeout or 5 s
  with Hide Automatically) and the bubbles' animation frames (1/60 s
  while one moves): the old presenter's (Notifications item).
- Settings panel focus: 0.05 s and 0.2 s, once each per opening (Build
  monitor item).

Old Menu bugs, for QUIRKS rows:
- WLAN Turn WLAN On and Off and Disconnect run the backend (nmcli) on the
  main thread (`WLANExtra.m` `turnWLANOn:`, `updateState`), so the bar
  hangs while NetworkManager answers.
- WLAN: cancelling the password dialog shows an error alert.
- The notification bubbles' colors are fixed in `NotificationPresenter.m`
  (compiled unchanged here), not drawn through the theme.

What the old Menu's adapter needs (with S11's):
- Skip `WLAN`, `Media`, `Notifications` and `BuildMonitor.gsmenuextra`
  while the status item of the same name is loaded; for Notifications
  this is a must (the second server would find the name taken).
- The media bundle needs nothing more: the old `MediaHub` answers the
  same names.

Left:
- MenuNext has no `Localizable.strings` yet; the items use the old keys.
- The shared base is to be unified with S12's (done in S12).
- The proposed timer rows above for ARCHITECTURE.
- `t_StatusItemsHost` counting installed bundles (above).

## S12: status items Battery, CPU, RAM, Brightness, Keyboard, Sound, Bluetooth

Seven more old extras run as status items in MenuNext, each a bundle in
`StatusItems/<Name>` built and installed (to `/System/Library/StatusItems`)
by rewrite/Menu's GNUmakefile like the Clock. Each principal class makes
its item through `[NSStatusBar systemStatusBar]`, imports `StatusBar.h`,
the shared base and the backend it reads from `Libraries/` (or the old
pane's library), and nothing else of Menu's. Identifiers are the old ones
with `menuextra` replaced by `statusitem`; `GSMenuExtraPriority`, the
user-visible strings and their English, German and Japanese translations
are the old extras'. An item takes no room until it has a value.

- CPU: the load since the last reading (`/proc/stat`, FreeBSD
  `kern.cp_time`), every 2 s as the old manager ticked; the first value
  shows after 2 s (the old extra showed one after 1 s). Menu "CPU: n%".
- RAM: memory in use without the kernel's cache (`/proc/meminfo`
  MemAvailable; FreeBSD sysctls and the old `RAMUsage.h`), every 2 s.
  Menu "RAM: n%" and used / total in GB or MB.
- Battery: no item without a battery (as the old `isCompatibleWithSystem`).
  Linux sysfs, OpenBSD apm, FreeBSD and NetBSD sysctls, EnergyBackend's
  pmset reading where it applies; every 10 s on Linux, 30 s elsewhere, as
  before. The bar is redrawn only when the icon changes (plugged in,
  charging, 90 and 40 percent). Menu: charge and state, source, time left,
  Power Mode (libCPUGovernorBackend, the governor set off the main
  thread), Stay awake at lid close (EnergyBackend's armer), Energy pane.
- Brightness: no item without a backlight. Reads the level when the menu
  opens and on `BrightnessChanged` (posted by both Menus' brightness keys,
  known by name); no timer. Increase and Decrease in seven steps, never
  quite dark; Display pane.
- Keyboard: libKeyboardBackend. Shows the layout's code while the
  Keyboard pane's list has two layouts or more, otherwise a zero length
  (no room; `visible` stays the person's choice). Layout names and the
  X server's layout are read off the main thread; a change in the pane
  arrives by its distributed notification. Choosing a layout applies it
  off the main thread (setxkbmap, the ISO key swap, the saved layout).
- Sound: libSoundBackend found off the main thread; JACK kept going by
  the old `JackSupervisor`, started with the item as before. Icon by
  volume and mute; `SoundVolumeChanged` (both Menus' volume keys). Menu:
  volume or "Sound: Unavailable", the JACK line, Mute, Volume Up and Down
  (off while muted), Sound pane.
- Bluetooth: no item without the stack's tools. `BluetoothMenuState.m`
  and `BluetoothMenuRefresher.m` compiled unchanged from
  `Menu/MenuExtras/BluetoothExtra` (reading off the main thread); every
  60 s while shown, as the old extra's own timer. The old menu.

All menus show the last reading, as the old extras' did: opening a menu
reads nothing (a fresh CPU reading would be the load of the few
milliseconds it takes to open the menu), except Brightness, which has no
timer and reads the level as the old extra did.

The base (one, in `StatusItems/Shared`, with S13's items): S13's
`StatusItemRefresh` (the timer that runs only while the item is shown,
at most once a second, firing at once when it is shown again),
`StatusItemImage` and `StatusItemPreferencesItem`, and, added here,
`StatusItemMake` (the item with a menu its owner fills from
`-fillMenu:` each time it opens, emptied first and filled once per
opening: setting a submenu while filling asks again), `StatusItemShow`
(title and image at the old extras' width: text of a sample, 8 of their
own, 4 on each side, the image and its gap; nothing redrawn when
unchanged), `StatusItemAddLine` and, with `STRINGS = yes`,
`StatusItemStrings.h`, included before every file of the bundle, so that
`NSLocalizedString` reads the bundle's own `Localizable.strings` (the old
extras' keys in English, German and Japanese, in `Shared/*.lproj`), also
in the old files compiled unchanged. S12 had written a base of its own
(a superclass in `StatusItems/Common`, 210 lines); S13's was smaller and
fits both, so the S12 items moved to it and `Common` is gone. The base
stays outside libStatusBar: that library is the documented interface
others build against, and these helpers are the built-in items' own.
`Shared.make` compiles it into each bundle under bundle-prefixed names,
as one process may not load two classes of one name.

The backlight backends of the old Menu (`BacklightBackend.m`, Sysfs,
FreeBSD, Wscons) are now built once as `Libraries/BacklightBackend`
(libBacklightBackend, sources left in `Menu/`), linked by MenuNext (its
brightness keys) and by `Brightness.bundle`: compiled into both, the
bundle's load logged "Loading two versions of SysfsBacklightBackend".

Defaults domain: MenuNext's `CFBundleIdentifier` is now
`io.github.gershwin-desktop.Menu` (MenuNextInfo.plist), so it reads and
writes the old Menu's domain (ARCHITECTURE section 9, PLAN "A/B setup");
GNUstep names the application domain after the bundle identifier (S11).
The smallest change that does it: no defaults code changes. Takeover
(MBTakeover) goes by the executable's name, not the identifier, and
`t_Takeover` passes; the old-key move (S11) now reads its own domain,
once, as before. The theme's images for the identifier are now Menu's,
which is what MenuNext should draw.

Files: `Libraries/BacklightBackend/GNUmakefile` (new);
`StatusItems/{Battery,CPU,RAM,Brightness,Keyboard,Sound,Bluetooth}/`
(new: `GNUmakefile`, `<Name>Info.plist`, `<Name>StatusItem.m`);
`StatusItems/Shared/` (`StatusItemRefresh.h/.m`, `Shared.make` extended;
new `StatusItemStrings.h`, `English.lproj`, `German.lproj`,
`Japanese.lproj`); `GNUmakefile` (`STATUS_ITEMS`, libBacklightBackend
instead of the four backlight files); `MenuNextInfo.plist`
(identifier); `Tests/Unit/GNUmakefile`, `t_StatusItems` (new), and the
old `t_RAMUsage`, `t_BluetoothMenuState`, `t_CPUGovernorBackend` built
here from `Menu/Tests/Unit`; `Tests/AB/scenarios/status-items.sh`.

Lines (`Tools/loc.sh -f`):

| Item | Files | Lines | Old |
|---|---|---|---|
| CPU | CPUStatusItem 82 | 82 | 161 |
| RAM | RAMStatusItem 117 | 117 | 191 |
| Battery | BatteryStatusItem 337 | 337 | 565 |
| Brightness | BrightnessStatusItem 81 | 81 | 176 |
| Keyboard | KeyboardStatusItem 146 | 146 | 174 |
| Sound | SoundStatusItem 112 | 112 | 277 |
| Bluetooth | BluetoothStatusItem 95 | 95 | 293 |
| Shared base, added by S12 | StatusItemRefresh 187 + 18 (was 109 + 10), StatusItemStrings.h 4 | +90 (209) | - |
| shared, outside (compiled unchanged from `Menu/`) | BluetoothMenuState 56, BluetoothMenuRefresher 65, RAMUsage.h 15; libBacklightBackend 248 | 384 | - |

The seven: 970 lines, 1,060 with what they added to the base (under the
card's 1,600), against the old 1,837.

Checked:
- `gmake` in `Libraries/BacklightBackend`, `Libraries/StatusBar`,
  `gmake -j2` in `rewrite/Menu` after `gmake clean` (all twelve bundles),
  `gmake -j1` in `Tests/Unit`: zero warnings.
- `t_StatusItems` 97 (the refresh: at once, every interval, never under a
  second, stopped while hidden, at once when shown; the menu from the last
  reading; redraws only on a change; the old widths; each item against
  stand-ins: CPU and RAM counts, battery sysfs and sysctl readings with
  the old t_BatteryRefresh and t_BatteryLidMenuItem cases, the backlight
  steps, keyboard layouts and the zero length, the sound system found off
  the main thread, JACK, mute and the volume steps, the Bluetooth stack
  read off the main thread and the radio switched; the built bundles:
  principal classes, two-page icons, German and Japanese strings);
  `t_RAMUsage` 10, `t_BluetoothMenuState` 40, `t_CPUGovernorBackend` 13
  built here against the same sources; S13's `t_WLANStatusItem` 29,
  `t_MediaStatusItem` 21, `t_NotificationsStatusItem` 18,
  `t_BuildMonitorStatusItem` 31; every other tool of `Tests/Unit` as
  before. In `Menu/Tests/Unit` (unchanged): `t_BatteryLidMenuItem` 8,
  `t_BatteryRefresh` 11, `t_RAMUsage` 10, `t_CPUGovernorBackend` 13,
  `t_BluetoothMenuState` 40, `t_SoundJackAlertPolicy` 27,
  `t_SoundJackSettingsModel` 71 (the last two cover the Sound pane's
  policy; the item only starts the supervisor).
- MenuNext, libStatusBar and libBacklightBackend installed to SYSTEM from
  the build copy; nothing new under `/Local`. MenuNext's log has no
  "Loading two versions" line.
- On a private display (`Tests/AB/session.sh`, :253), old Menu and
  MenuNext one after the other in the same session: CPU, RAM, Sound,
  Keyboard and Clock show at the same places with the same values (CPU
  52% and 51% under the same load); each menu opens by mouse and, from
  the clock, by Left; Keyboard's menu switches the layout (US to DE, the
  saved layout and setxkbmap follow); CPU went 2% to 100% and RAM 5% to
  30% under load and back. The chroot has no backlight, no
  `/sys/class/power_supply` entries and no bluetoothctl: Battery,
  Brightness and Bluetooth show in neither Menu.
- `ab.sh run` of `status-items` for both Menus: 0 failed (with S13's
  expects; the S12 part: values shown, every shown item's menu opened, 8
  of 8, the layout switched). The notification S13's part sends is
  closed first: a click on the bar takes the bubble away, which hid the
  menu that opened from the count of windows.

Old Menu bugs, for QUIRKS rows:
- `SoundExtra.m` and `BrightnessExtra.m` have `refreshTimerFired:`
  methods nothing calls (dead code).

What the old Menu's adapter needs (with S11's and S13's):
- Link libBacklightBackend instead of compiling the four backlight files
  before it loads `Brightness.bundle` (two classes of one name
  otherwise).
- Skip each old `.gsmenuextra` whose status item is loaded; for Bluetooth
  this is a must (both carry `BluetoothMenuState`).
- The Keyboard pane's sync of the old extra's enabled state
  (`KeyboardBackend +syncKeyboardMenuExtraWithMenuLayouts`) should also
  write `StatusItem Visible io.github.gershwin-desktop.statusitem.keyboard`.

Left:
- The JACK line keeps English in MenuNext: `JackSupervisor` localizes
  through the main bundle; the item translates the fixed lines it knows.
- The Clock and S13's items read MenuNext's strings (it has none yet);
  `STRINGS = yes` in their makefiles, with their keys added to
  `Shared/*.lproj`, would translate them the same way.
- S13's items could use `StatusItemMake`, `StatusItemShow` and
  `StatusItemAddLine` and drop their own menu guard.

## S14: status items, the host's remaining behavior

MenuNext's status items host now does what the old extras host did beyond
showing the items, as the QUIRKS dispositions say, plus the documented
reordering and removal the old Menu never had.

- Command-drag (STATUS-ITEMS.md "Reordering and removing"): a press with
  Command on an item of the strip runs a small tracking loop in the
  strip's menu view; the item follows the pointer along the bar, the
  strip is not built again meanwhile. Released on the bar, it stands
  before the item whose middle it did not pass (`MBStatusItemsDropSlot`,
  `MBStatusItemsMoved`: hidden items keep their places among the others)
  and every item's `StatusItem Position` is saved under its autosave
  name, so the order holds after a restart. Released more than a bar's
  thickness below the bar (`MBStatusItemsDraggedOff`), the item is
  removed when its behavior has `NSStatusItemBehaviorRemovalAllowed`
  (`SBStatusItemRemoveByUser`: `visible` NO, saved) and springs back
  otherwise. Menu's own items (those of the bundles it loads) get
  `RemovalAllowed`, as the pane can untick each; a removed item also
  leaves the pane's `GSMenuExtraEnabled` list
  (`MBStatusItemsEnabledWithout`), so the pane shows it unticked and
  ticking it there brings it back.
- The pane's change (Q377): the host observes the pane's distributed
  notification `io.github.gershwin-desktop.Menu.ExtrasChanged`,
  synchronizes the defaults, and applies the pane's list (still the old
  extras' identifiers, `menuextra` -> `statusitem`) as the items'
  `visible` (Q368 and Q371 as at the first move). The same notification
  searches the folders again (Q382, disposition "push instead of poll":
  no 10 s poll): a new bundle is loaded, the items of a bundle gone leave
  the bar and its instance is dropped; its code stays loaded (Q383).
  libStatusBar now starts a name scope's count again each time the scope
  is set, so a bundle made afresh gets its names, and saved places, back.
- The highlight (Q363): the strip's cell shows an item's alternate image
  while highlighted, else its named image tinted in the theme's
  `selectedMenuItemTextColor` (each rep by itself, cached by name);
  images without a name (programs' icons) are left alone. No method
  exchange on the toolkit's cell: the entry is ours, built per strip.
- The slide (Q386): when the strip is built again, every item whose place
  moved slides there from where it was drawn (the damped spring of the old
  `GSExtrasMenuView`, 0.45 s, one overshoot, `MBStatusItemsSlideRemaining`);
  a build that moves nothing leaves a running slide alone. Its 60 Hz timer
  runs only during a slide, in the three run loop modes (ARCHITECTURE
  "Timers": Status items slide).
- The menu's delegate: the toolkit sends neither `menuWillOpen:` nor
  `menuDidClose:` for a menu hanging off a horizontal menu view, so the
  strip's menu view sends them when it attaches an item's menu (mouse or
  keyboard) and when the menu is detached or tracking ends, once each;
  `-popUpStatusItemMenu:` tells the delegate before it pops up and when
  that menu's tracking ends. WLAN's read on opening and the Clock's world
  clock now run in MenuNext.
- Idle cost (DIFFERENCES.md, V1): items left out by the session's list
  (`-GSMenuExtraEnabled '()'`) were only kept off the strip, so their
  refreshes ran (WLAN's nmcli every 10 s). The host now hides them for the
  run through libStatusBar (`SBStatusItemHideForSession`): `visible` reads
  NO, observers are told, nothing is saved; the refresh base stops.
  Every bundle is still loaded, as the old Menu loads every extra whether
  enabled or not: the notifications bundle serves
  `org.freedesktop.Notifications` while its bell is hidden.
- Linking: gnustep-make puts the domains' library folders ahead of a
  makefile's `-L`, so with libStatusBar installed the older installed copy
  was linked; MenuNext, t_StatusItemsHost and t_StatusBar add the tree's
  folder to their LDFLAGS too.

Differs from the old Menu:
- The old Menu has no dragging of its extras at all (neither moving nor
  removing; `GSExtrasMenuView` only slides them, its comment's "drag" is
  menu tracking): order and choice come only from the pane. Command-drag
  is new, as the documented interface describes it.
- The old Menu polls the extras folders every 10 s; MenuNext searches
  them at start and on the pane's notification only (Q382 disposition).
- The old Menu tints highlighted named icons in its extras' own menus
  too (method exchange on every menu item cell); MenuNext only on the
  strip (Q363 disposition).
- The old slide reaches out left of the group for an item coming from
  further left than the group now starts; MenuNext's strip clips that
  item until it is inside the strip.
- Not done: menus of items folded into the overflow item get no
  `menuWillOpen:`/`menuDidClose:` (the toolkit's own menu view opens
  them); a popped-up menu dismissed without tracking gets no
  `menuDidClose:`.

Files: `Sources/StatusItems/MBStatusItemsHost.{h,m}`,
`MBStatusItemsLayout.{h,m}`; `Libraries/StatusBar/` (`SBStatusBar.m`,
`SBStatusItem.m`, `SBStatusItemPrivate.h`, `StatusBarHost.h`,
`Tests/t_StatusBar.m`, `Tests/GNUmakefile`); `GNUmakefile` (LDFLAGS);
`Tests/Unit/t_StatusItemsHost.m`, `t_StatusItemsLayout.m`, `GNUmakefile`;
`Tests/Clients/pane-client.m` (new), `GNUmakefile`, `README.md`;
`Tests/AB/scenarios/status-items.sh`; `ARCHITECTURE.md` (timer row);
`STATUS-ITEMS.md` (Menu's own items, left out for one run).

Lines (`Tools/loc.sh -f`):

| Module | Files | Lines | Budget |
|---|---|---|---|
| Status items host | MBStatusItemsHost 875 + 12, MBStatusItemsLayout 151 + 13 | 1,051 (S11: 624) | 500 (650 with 30 %) |
| Status bar library | SBStatusBar 181, SBStatusItem 321, headers 54 | 556 (S11: 534) | 600 |
| Stand-in | pane-client 23 | 23 | - |

The host is 401 lines over its 650. What the 427 new lines are, roughly:
the slide about 100 (menu view frames and timer, the strip's memory of
places), Command-drag about 85 (tracking loop, drop, saving, the pure
rules), the pane's change and the rescan about 75 (the installed list,
applying the pane's list, items of a gone bundle, Menu's items made
removable, the pane's list after a removal), the delegate calls about 40,
the highlight about 45, the session's hiding and wiring the rest. The
slide and the highlight are "Bar UI" in their QUIRKS dispositions (Q363,
Q386); moved to a file of their own there they would leave the host at
about 900. The old extras host for the same behavior: MenuExtraManager
1,419, GSExtrasMenuView 410, TintedMenuItemCell 145 lines (raw).

Checked:
- `gmake` in `Libraries/StatusBar` and its `Tests`, `gmake -j2` in
  `rewrite/Menu`, `gmake -j1` in `Tests/Unit`: zero warnings;
  `sh rewrite/Menu/Tests/ci-build.sh` exits 0 without warnings.
- `t_StatusBar` 74 (session hiding, a scope set again);
  `t_StatusItemsLayout` 36 (drop slot, off the bar, the move, the pane's
  list after a removal, the slide); `t_StatusItemsHost` 63 (Menu's items
  removable, the highlight's tint and alternate image and unnamed images
  left alone, the delegate on open and close and on pop-up, Command-drag
  moving with its slide and the saved places, springing back, removal and
  the pane's list, the session's list hiding without saving, the pane's
  choice); every other tool of `Tests/Unit` passes as before.
- On `:257` (`Tests/AB/session.sh`, MenuNext from the build copy with
  the copy's libStatusBar preloaded, `AB_EXTRAS=1`, private HOME), with
  xdotool (GNUstep's Command is Alt here): the clock Command-dragged to
  the left end stays there after a restart; the sound item dragged off
  leaves the bar and the pane's list, and comes back 0.16 s after the
  pane's write and notification (`Tests/Clients/pane-client`); WLAN
  dragged off stays off after a restart and comes back from the pane; a
  pane change hiding CPU shows in 0.17 s; a clicked item's icon shows
  white on the highlight; opening WLAN's menu runs its read at once.
- `ab.sh run` of `status-items` on `:257`, old Menu (installed) and
  MenuNext (build copy): every expect holds on both, the two new pane
  steps included.
- Idle (60 s after 20 s, ticks from /proc/PID/stat, no stand-ins):
  status items off 8 ticks before, 2 after; on 13 before, 17 after (the
  CPU and RAM items refresh every second; one run each, so within
  noise). RSS: off 61.8 MB before, 62.6 MB after; on 62.0 MB, 62.9 MB
  (single runs; the after runs map the build copy's library by
  LD_PRELOAD).

## R1: regressions of V1

The regressions and unexplained A/B differences of DIFFERENCES.md (V1).

- Late D-Bus export (dbusmenu-late-export-3000 and -600). MenuNext read a
  registration at once and retried after 0.2, 0.4, 0.8, 1.6 and 3.2 s,
  then never; a focus report of the same window is no event, so a program
  exporting later than the next retry waited for it, and one more than
  about 6 s late never got its menus. The old Menu reads every 0.1 s for
  1.5 s after each focus event (AppMenuWidget's wait, a GetLayout each
  time; seen with dbus-monitor: 34 calls about 0.1 s apart). Now the
  window in front is read every 0.05 s for at most 10 s each time it comes
  forward (`-[MBDBusMenuSource windowCameForward:]` from each focus
  report), others by the backoff, one retry at a time: nothing is polled
  for ever. The stand-in exported only after dispatching, so a call in its
  poll gap was refused and set the export moment itself, which favored a
  Menu asking twice in a row; it now answers every call after the export
  time and prints `exported-at`. The step times are rounded by the 0.2 s
  polling of `lib.sh`, so the scenarios note `menus N ms after the export`
  (`menus_after_export`).
- First menu after start. The X thread's first focus report waited on the
  main run loop until the rest of the start was done (status items about
  50 ms), and the first program name read every desktop entry (about
  23 ms). The first report is now handled right after the X thread starts
  (`-[MBXThread deliverFirstReportWithin:]`, an NSCondition, at most
  0.25 s); the status items, the search, the sources and the inspector
  start after it, and menu requests the core makes before the sources exist
  are queued (`earlyRequests`). `-[MBAppNames prepare]` reads the names on
  a thread while AppKit starts.
- Inspector label: MenuNext's `MBNoteSources` leaves the application menu
  Menu built for Quit unnamed, so both inspectors say `"menu"`. The old
  inspector loses the labels of pushed menus (QUIRKS S45, new);
  `gs-change-menu` marks that step with `label_bug S45 after` and
  `ab.sh compare` compares it without `"source"` lines.
- Grab width with status items on: `menu-inspect same` compares grabs of
  the same height on the common width (exit 3: equal there), and
  `ab.sh compare` reports such steps "same but explained". The summary
  counts them apart.
- `gmake clean` removes the objects of sources outside the directory
  (`Menu`, `Processes`, Tests/Unit's `Sources`, `StatusItems`), which
  gnustep-make puts beside it, while they hold only objects.

Files: `Sources/DBus/MBDBusMenuSource.{h,m}`, `MBDBusRegistry.h`,
`Sources/X/MBXThread.{h,m}`, `Sources/Core/MBAppNames.{h,m}`,
`Sources/main.m`; `GNUmakefile`, `Tests/Unit/GNUmakefile`;
`Tests/Unit/t_DBusMenuSource.m`, `t_FocusWindows.m`;
`Tests/Clients/dbusmenu-client.c`, `README.md`; `Tests/AB/ab.sh`,
`lib.sh`, `menu-inspect.m`, `README.md`, scenarios
`dbusmenu-late-export-600.sh`, `-3000.sh`, `gs-change-menu.sh`;
`ARCHITECTURE.md` (late export timer and source rows), `QUIRKS.md` (S45),
`DIFFERENCES.md`.

Checked:
- Zero warnings; `sh rewrite/Menu/Tests/ci-build.sh` exits 0. Unit tests:
  39 tools, 1404 passed, 0 failed. `t_DBusMenuSource` "late export of the
  window in front (Q155, R1)" (export in front, in the background, after
  the backoff, coming forward again after the wait) failed 3 with the
  reads in front turned off; `t_FocusWindows` "the first report is
  delivered at once, without the run loop" failed with it stubbed.
- A/B on :243, five compares of each late export scenario: every step
  same. Menus after the export, new against old: 3000: 6, 51, 34, 2, 14
  against 75, 67, 82, 49, 88 ms (no later in 5 of 5); 600: 44, 43, 42, 46,
  47 against 53, 46, 23, 68, 76 ms (no later in 4 of 5). With polling on
  both sides (0.1 s old, 0.05 s new) a single run cannot be guaranteed;
  at 600 ms the new reads keep a fixed phase to the export (about 45 ms).
- Stand-in tier, status items off: 87 steps same, 2 same but explained,
  0 unexplained, 0 failures; exit 0.
- Perf on :245 (DIFFERENCES.md "After R1"): start_to_first_menu_ms 116.7
  and 135.8 against the old Menu's 157.0 and 171.0; start_to_bar 106.6
  and 119.2 against 146.4 and 157.7.

Not done: the real tier and `AB_EXTRAS=1` were not run again. RSS is
1.3 MB higher with R1 than without (quick perf runs before S14, 63.0
against 64.3 MB), probably the names read on a second thread (its own
malloc arena); not chased here.

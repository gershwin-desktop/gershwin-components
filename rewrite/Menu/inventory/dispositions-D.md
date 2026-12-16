# Dispositions, card R1.1-D: sections 12 to 18

QUIRKS.md sections 12 (status items host), 13 (system actions, power,
About), 14 (startup, instance takeover, lifecycle), 15 (other), 16
(historical), 17 (dead code) and 18 (suspected bugs, with the stand-in
table S02-S08). Rows of section 17 carry their first-pass id; rows of
section 18 their S id. Old code was read at the symbols QUIRKS names
(`Menu/`, branch `rewrite`). "Candidate n" is the numbered list of fixes
at the cause in PLAN.md, phase 1. Tests marked "(to write)" do not exist
yet; t_ files without that mark exist in `Menu/Tests/Unit` and are ported.
"Port" means the tested pure code moves over as it is.

| Id | Disposition | Module | Test in the rewrite |
|----|-------------|--------|---------------------|
| Q363 | `once:` the bar view draws status item images itself (candidate 8), so the method exchange on the theme's cell goes; tinting named images while highlighted, cached per name, application icons untouched, stays in that drawing code. | Bar UI | t_StatusItemDrawing (to write; port the four sets of t_TintedMenuItemCell) |
| Q364 | `model:` push instead of poll: the host never calls into an item for title, icon, width or visibility; items set their button. Only loading a bundle and creating its principal class stays in one `@try` of the host (loaded code). | Status items host | t_StatusItemHost "a bundle that throws on load" (to write) |
| Q365 | `model:` `length` is a pushed property of NSStatusItem; negative values other than the two constants count as 0; the layout is recomputed on every change, so there is no width cache to go stale. | Status items host | t_StatusBar "length" (to write, libStatusBar); t_StatusItemLayout "zero length" (to write) |
| Q366 | `once:` the host reads a bundle's identifier and first position through `-[NSBundle infoDictionary]`, which finds the `Info-gnustep.plist` GNUstep make installs; never a path to `Info.plist`. | Status items host | t_StatusItemHost "identifier of an installed bundle" (to write) |
| Q367 | `model:` one Distributed Objects thread (candidate 9): opening a preference pane goes through the System launcher of Q393/Q394, never a main-thread NSWorkspace wait; the extras context object disappears with the protocol. | System | t_SystemLaunch "preference pane" (to write) |
| Q368 | `once:` the one-time migration of `GSMenuExtraEnabled` to `StatusItem Visible <name>` reads an empty saved list as "all hidden" and only a missing key as "all visible". MenuPrefPane writes the new keys (this repository). | Status items host | t_StatusItemDefaults "migration of an empty enabled list" (to write) |
| Q369 | `once:` the host lists the status item folders with a depth cap and a set of visited real paths: the folders are on a file system we do not control and may hold symlink loops. | Status items host | t_StatusItemHost "symlink loop in a search folder" (to write) |
| Q370 | `model:` a bundle with nothing to show on this system simply creates no NSStatusItem; the host has no compatibility hook and lists only items that exist. | Status items host | t_StatusItemHost "a bundle that makes no item" (to write) |
| Q371 | `model:` visibility is a key per autosave name; an item without a key is visible, so stale keys hide nothing. The migration ignores an old enabled set that names no installed item. | Status items host | t_StatusItemDefaults "stale enabled set" (to write) |
| Q372 | `model:` one opaque bar view (candidate 8): status items are not items of an extras NSMenu; their menus are popped up under the item, never attached, so there is no supermenu to detach and no cell list to grow. | Status items host | t_StatusItemHost "menu shown twice" (to write) |
| Q373 | `model:` the layout is a pure function of the items (visible, length, saved position); an item of zero length gets no padding and returns at its saved place; nothing keeps a separate list of hidden items or a stale icon. | Status items host | t_StatusItemLayout "an item leaves and returns" (to write; port the model of t_ExtrasBarLayout) |
| Q374 | `once:` overflow stays in the host's pure layout: leftmost items fold into one overflow item whose menu offers them; `visible` stays YES. Menus are popped, not moved between NSMenus, so the "already in a menu" trap is gone. See the disagreement below. | Status items host | t_StatusItemLayout "overflow" (to write); scenario statusitems-overflow (to write) |
| Q375 | `model:` geometry is pure (candidate 11): the edge margin is one constant of the ported MenuBarLayout, used both to place the group and to lay out the items. | Bar UI | t_MenuBarLayout "status items margin" (port, set to add) |
| Q376 | `model:` one pure width rule: an item's room is its length plus the host's padding, computed in the layout function only; no second "width in bar" to disagree with. | Status items host | t_StatusItemLayout "widths" (to write; port t_ExtrasMenuViewWidths "extras menu view widths") |
| Q377 | `once:` a change of visibility or order from the pane reaches Menu as one distributed notification; the host synchronizes defaults before reading, because GNUstep caches defaults per process. | Status items host | t_StatusItemDefaults "change from another process" (to write) |
| Q378 | `model:` push: the host never rebuilds an item's menu, it pops up the menu the item set; a value changing while the menu is open is the item's update of its own NSMenu, so no rebuild guard. | Status items host | t_StatusItemHost "value changes while the menu is open" (to write) |
| Q379 | `model:` push instead of poll: no host tick; items change their button when their value changes (shared refresh base of the status items, part 3) and build menus in `menuNeedsUpdate:`. | Status items host | t_StatusItemHost "no host timer" (to write) |
| Q380 | `model:` push instead of poll: there is no host update timer whose list could go stale or whose items could throw per tick. | Status items host | covered by t_StatusItemHost "no host timer" (to write) |
| Q381 | `once:` the bundle's Info.plist key for default visibility (PLAN mapping of `enabledByDefault`) gives an item's first visibility, written once under its autosave keys; a later untick is kept. | Status items host | t_StatusItemDefaults "first visibility from the bundle" (to write) |
| Q382 | `model:` push instead of poll: no 10 s folder poll; the host rescans at start and on the distributed notification of Q377. GNUstep cannot unload code, and replacing loaded files crashed Menu (Q436). | Status items host | t_StatusItemHost "rescan on notification" (to write) |
| Q383 | `once:` one loaded bundle per identifier (first search domain wins); a bundle gone at rescan only has its item removed from the bar, its code stays loaded. | Status items host | t_StatusItemHost "duplicate identifiers" (to write) |
| Q384 | `model:` autosaveName: the library writes `StatusItem Position` and `StatusItem Visible` of an item together on each change and synchronizes at once, so the two never disagree. | Status items host | t_StatusBar "autosave" (to write, libStatusBar) |
| Q385 | `model:` one opaque bar view (candidate 8) draws the items from the host's list; there are no NSMenuView cells that can lag behind the item count. | Bar UI | scenario statusitems-add-remove (to write) |
| Q386 | `once:` the damped slide (about 0.45 s, one overshoot) stays in the bar view; its 60 Hz timer runs only during a slide, in the three run loop modes, and is listed in ARCHITECTURE.md. | Bar UI | t_StatusItemLayout "slide" (to write; port the slide sets of t_ExtrasMenuViewWidths) |
| Q387 | `model:` pure geometry (candidate 11): the items' right edge is fixed at the clock group's left, so a growing group extends left. | Bar UI | t_MenuBarLayout "items anchored on the right" (port, set to add) |
| Q388 | `model:` one opaque bar view (candidate 8): item widths come from the host's layout, the theme's menu width hook is never asked for the bar. | Bar UI | t_StatusItemLayout "widths" (to write) |
| Q389 | `model:` one opaque bar view (candidate 8): a changed item marks only its own rect for display, so each icon is sent once. | Bar UI | Tests/Perf idle X requests (R0.7) |
| Q390 | `model:` item menus are popped up, never attached to a bar menu (Q372), so a shared submenu cannot be refused or re-enter a build; the Clock item builds its world-clock submenu per menu. | Status items host | t_ClockMenu (port) |
| Q391 | `cause:` every status item bundle builds with ARC from one shared makefile fragment (this repository, done for the extras in be7c5623, the old Menu already gains); menus are built on open (Q379). | Status items host | Tests/Perf resident memory after an hour (R0.7) |
| Q392 | `once:` the first order, before anything is saved, comes from `GSMenuExtraPriority` through one comparator, as today; afterwards from `StatusItem Position`. | Status items host | t_StatusItemDefaults "first order by priority" (to write) |
| Q393 | `model:` the main thread never waits (one Distributed Objects thread, candidate 9): launches run off the main thread after the menu has closed. | System | t_SystemLaunch (to write); scenario launch-from-applications (to write, replaces search_launch_processes.uitest) |
| Q394 | `once:` the System launcher starts an application bundle by its executable, System domain copy first, because GNUstep's `openURL:` opens a bundle directory as a file. A libs-gui fix is possible (owner's answer). | System | t_SystemLaunch "application bundle" (to write) |
| Q395 | `model:` explicit state: the Bar state reports the end of tracking, and the power dialog opens on that event; the 0.3 s and 0.15 s timers go. | System | scenario power-dialog-after-menu (to write) |
| Q396 | `once:` the power button is read from X (`XF86PowerOff`) and from `/dev/input/event*` (`KEY_POWER`) because the X server does not reliably deliver it to the root grab. | Shortcuts | t_MenuPowerKey (port); t_PowerKeyDevice (to write) |
| Q397 | `once:` the evdev reader drains a device that reports POLLHUP or POLLERR, then closes it; non-blocking fds drained to EAGAIN, at most 16 devices, thread ends with no device left. | Shortcuts | t_PowerKeyDevice "a device that goes away" (to write, with a pipe) |
| Q398 | `once:` Menu starts the display-sleep follower where powerd decides, because Menu is the process that lives for the whole session; gershwin-session is plain C and cannot host the Objective-C follower. | System | none possible without powerd; real-program check on NextBSD |
| Q399 | `once:` one Command-W check (MenuCloseKey) shared by every window of Menu, since Menu has no File menu giving them Close Window. | System | t_AboutComputerPanel "closes with Command-W" (port); t_ForceQuitPanel "Command-W" (to write) |
| Q400 | `once:` the System actions pick the command of the running system (`/run/systemd/system`, else poweroff/reboot, `shutdown -p/-r` on the BSDs, NextBSD's reboot). | System | t_SystemActions "command per system" (to write, stand-in root) |
| Q401 | `once:` log out sends TERM to the session supervisor (gershwin-session's interface); without a supervisor Workspace is stopped. | System | t_SystemActions "log out" (to write, stand-in supervisor) |
| Q402 | `once:` SIGUSR1/SIGUSR2 pause and resume gershwin-session's restarts around every power action, resumed on cancel and failure; that is the supervisor's protocol. | System | t_SystemActions "supervisor paused and resumed" (to write) |
| Q403 | `once:` programs are asked to quit over Distributed Objects before the command (like the Workspace's log out), on the one Distributed Objects thread, Menu excluded, 3 s per request. | System | t_SystemActions "programs asked to quit" (to write, with gs-client) |
| Q404 | `once:` 30 s grace, then a dialog naming programs still running; Cancel aborts, Kill sends SIGTERM, waits 2 s and continues, as the Workspace's log out does. | System | t_SystemActions "programs that do not quit" (to write) |
| Q405 | `model:` the main thread never waits: the power command runs off it; the 8 s "system is going down" rule and the alert on failure stay in System. | System | t_SystemActions "slow command" (to write) |
| Q406 | `model:` the main thread never waits: sleep (pmset through sudo) runs off it. | System | t_SystemActions "sleep" (to write) |
| Q407 | `once:` the tested power key phase (up, held, held long; 5 s; a press seen by X and evdev counts once). | Shortcuts | t_MenuPowerKey (port) |
| Q408 | `once:` port AboutComputerInfo: NAME then PRETTY_NAME, VERSION_ID then VERSION, kernel name without os-release. | System | t_AboutComputerInfo "the operating system" (port) |
| Q409 | `once:` port AboutComputerInfo: device tree model, chip and core names on ARM Linux and the BSDs. | System | t_AboutComputerInfo "the processor", "the Raspberry Pi" (port) |
| Q410 | `once:` port AboutComputerInfo: Raspberry Pi revision code tables and the memory size as sold. | System | t_AboutComputerInfo "the Raspberry Pi" (port) |
| Q411 | `once:` port AboutComputerInfo: hypervisor name from CPUID or `/sys/hypervisor/type` as the model. | System | t_AboutComputerInfo "the virtual machine" (port) |
| Q412 | `once:` the serial number through `sudo -A` with SudoAskPass on a click, off the main thread, answer kept for the session, a refusal not asked again until the panel reopens. | System | t_AboutComputerInfo (port); t_AboutComputerPanel "serial asked once per opening" (to write) |
| Q413 | `once:` placeholder serials shown as the firmware gives them. | System | t_AboutComputerInfo "the serial number" (port) |
| Q414 | `once:` Raspberry Pi serial from the device tree, else `/proc/cpuinfo`. | System | t_AboutComputerInfo "the Raspberry Pi" (port) |
| Q415 | `once:` BSD tools looked up in their directories whatever PATH says, kenv before sysctl. | System | t_AboutComputerInfo "this machine" (port) |
| Q416 | `once:` the model line uses the product version when it holds the marketing name, else the product name. | System | t_AboutComputerInfo "the model name" (to write) |
| Q417 | `once:` disk sizes in powers of 1000, free space from `f_bavail`. | System | t_AboutComputerInfo "the display server and the memory" (port) |
| Q418 | `once:` display server names shortened ("X.Org", "XLibre", "Wayland"). | System | t_AboutComputerInfo "the display server and the memory" (port) |
| Q419 | `once:` an empty value shows the translated "Unknown". | System | t_AboutComputerPanel "unknown values" (to write) |
| Q420 | `once:` long model names shrink 18 to 10 points, values wrap, label column as wide as the longest translation. | System | t_AboutComputerPanel "long names" (to write) |
| Q421 | `once:` the panel reads the system again each time it opens. | System | t_AboutComputerPanel "read on open" (to write) |
| Q422 | `once:` More Info... only when System Profiler is installed. | System | t_AboutComputerPanel "More Info" (to write) |
| Q423 | `once:` Menu activates itself before showing its panel, because a background program is never active by itself. | System | scenario about-panel (to write) |
| Q424 | `cause:` candidate 1: Workspace's menus are pushed by its native client, so the desktop menu appears when the push arrives; no 0.5 s x 15 start retry. The old Menu could drop its retry once pushes are trusted. | Bar state | t_MenuBarStateMachine "the desktop's menus at start" (port); scenario desktop-at-start (to write) |
| Q425 | `model:` explicit state: the bar starts in the state that shows the system menu, built from the model after launch finished; no deferred setup inside a trap. | Bar state | scenario menu-restart (to write, harness scene) |
| Q426 | `model:` one model: sources turn foreign input into MBMenuNode values and reject what they cannot read; rendering a valid model has no foreign failure to fall back from. | Model | t_MBMenuNode "malformed input" (to write); scenario gs-crash |
| Q427 | `once:` one teardown function in System, in order: status items, power key reader, X thread (grabs), Distributed Objects thread. | System | scenario menu-exit-releases-grabs (to write) |
| Q428 | `once:` port MenuInstanceTakeover: the `_MENU_S<n>` manager selection per display (ICCCM rule), only the same executable is ended. See the remark on MenuNext below. | System | t_MenuInstanceTakeover (port); scenario takeover (to write) |
| Q429 | `once:` SIGPIPE and SIGHUP ignored at start in main. | System | t_Lifecycle "ignored signals" (to write) |
| Q430 | `once:` termination signals go through a self-pipe read in the default, tracking and modal modes; `alarm` forces exit, a second signal exits at once. | System | scenario sigterm-while-menu-open (to write) |
| Q431 | `model:` the X connection belongs to the X thread; the server drops passive grabs when it closes, and the ordered teardown (Q427) releases them first; no separate `atexit` cleanup. | Shortcuts | scenario menu-exit-releases-grabs (to write) |
| Q432 | `once:` `applicationShouldTerminateAfterLastWindowClosed:` returns NO; Menu has no regular window. | System | t_Lifecycle "last window closed" (to write) |
| Q433 | `drop:` libs-gui's `-run` returns only after `-stop:` or a termination reply (read in NSApplication.m); Menu calls neither and its `terminate:` exits, so the keep-alive loop never runs. | - | - |
| Q434 | `once:` port CrashHandler: installed first in main, alternate signal stack, async-signal-safe log, core dumps enabled. | System | t_CrashHandler "a fatal signal writes the log" (to write) |
| Q435 | `cause:` libs-base should run `NSRunLoopCommonModes` as the set of common modes (another repository, owner's answer); until then one helper names the three modes and every listed timer uses it. | System | t_RunLoopModes "timer fires while tracking" (to write) |
| Q436 | `cause:` the rewrite's GNUmakefile installs each bundle under a temporary name and renames it into place (10d37578 recipe, this repository; the old Menu already has it). | System | scenario install-while-running (to write) |
| Q437 | `once:` `GSSuppressAppIcon` in the rewrite's Info.plist. | System | scenario no-app-icon (to write) |
| Q438 | `model:` one model and its diff: the command menu is a constant model value, so its rendered menu is built once and never rebuilt or released on a switch. | Bar UI | t_MenuDiff "unchanged subtree reused" (to write); Tests/Perf switch CPU (R0.7) |
| Q439 | `model:` one opaque bar view (candidate 8) positions each dropdown when it opens; there are no bar generations whose menu views carry stale frames. | Bar UI | scenario applications-dropdown-position (to write) |
| Q440 | `model:` the model carries enabled; Bar UI renders with auto-enabling off, so a submenu filled on open stays enabled. | Bar UI | t_BarMenuRender "lazy submenu stays enabled" (to write) |
| Q441 | `model:` push instead of poll: the application list is rescanned only when a folder's modification date moved, checked on the press, and shared with search; no `menuNeedsUpdate:` throttle or 30 s cache. | Search | t_AppList "rescan only when a folder changed" (to write) |
| Q442 | `once:` the application scanner dedupes by bundle id or lowercase name, higher domain first, skips hidden folders, caps depth: copies in several domains and symlink loops are on disks we do not control. | Search | t_AppList "duplicates", "symlink loop" (to write) |
| Q443 | `once:` port MenuSizedIcon: each icon scaled once to 36 px by averaging pixels, in its own pool, kept per path; drawing into a bitmap context gives empty images in GNUstep. | Search | t_MenuSizedIcon (to write) |
| Q444 | `once:` port MenuItemsFolder: folder date checked on the press, subfolders read when their submenu opens, icons of the opening folder first. | System | t_MenuItemsFolder (port); t_MenuItemsFolder "date rules" (to write) |
| Q445 | `open:` whether `malloc_trim` still matters once icons are small and cached; R0.7 resident memory after listing applications on glibc decides. | System | Tests/Perf resident memory (R0.7) |
| Q446 | `once:` port MenuItemsFolder limits: 100 entries, hidden files and dead links left out, bundles as single entries. | System | t_MenuItemsFolder "the folder", "entries", "depth", "many items" (port) |
| Q447 | `cause:` the jackd socket probe lives in Sound's JackSupport (this repository), used by both Menus' Sound item; running libjack in a helper process would remove the remaining risk (owner's answer). | Status items host | t_JackSupport (existing) |
| Q448 | `once:` each bound sits with its input: X property sizes in Focus, GMenu depth and cycles in GMenu source, folder loops in Q369/Q442, evdev in Q397; backoff, keep-alive and Introspect go (Q424, Q433, DBusMenu source). | Focus | t_Focus "hostile properties" (to write); per-module hostile input sets |
| Q449 | `drop:` historical, removed in a63221e7; candidate 3 makes vanished windows a normal event, nothing records them. | - | - |
| Q450 | `drop:` historical review before the state machine; the rules that remain are rows Q018-Q036, held by the ported MenuBarStateMachine. | - | - |
| A81 | `drop:` dead code, `menuBarX11Windows` has no caller. | - | - |
| A107 | `drop:` dead code, `createTimeMenu` returns at once; the clock is a status item. | - | - |
| A116 | `drop:` dead code, the NSMenuView `drawRect:` exchange only calls the original. | - | - |
| A139 | `drop:` dead code, `getAllVisibleWindowApplications` has no caller. The `_MENU_APPLICATIONS` root property next to it is live (the window manager reads it) and stays with Q115. | - | - |
| A140 | `drop:` dead code, `windowIndicatesMenuSupport:` has no caller. | - | - |
| A161 | `drop:` dead code, GSWeakTimer is used by no file. | - | - |
| B25 | `drop:` dead code, the three `handle...Window:` methods of DBusMenuImporter have no caller. | - | - |
| B37 | `drop:` dead code, `parseLayoutItem:isRoot:` has no caller (line 168 calls the five-argument variant). | - | - |
| B56 | `drop:` dead code, `parseGMenuModelItem:` and `createMenuItemFromGModelItem:` only call each other. | - | - |
| B92 (D177) | `drop:` dead code, MenuCacheManager with caching off; candidate 10 (a model value per registration needs no cache). | - | - |
| S01 | `bug:` fixed in the toolkit modules (5bd0150a, this repository); shared by both Menus, so its test is plain on both. | Native source | ToolkitModules/tests/Unit/t_MainSync (existing) |
| S02 | `bug:` fixed in the old Menu (ec404e21), plain test on both; in the rewrite candidate 1 (RegisterWindow, NameOwnerChanged, LayoutUpdated) leaves no retry to race. | DBusMenu source | scenarios dbusmenu-late-export-3000, dbusmenu-late-export-600 |
| S03 | `drop:` not a Menu bug: the stand-in lacked `_NET_WM_PID` on its helper window; the focus-juggle check is now required and belongs to Q033. | - | - |
| S04 | `bug:` fixed in the old Menu (9a695585), plain test on both; the native source notices a dead connection or process when it asks, on the Distributed Objects thread. | Native source | scenario gs-crash; check-gs-client.sh case 9 |
| S05 | `bug:` fixed in the old Menu (edda7a2f), plain test on both; `normalizeMenu` moves Quit out of File; no Quit added for GNUstep programs without one, on purpose. | Model | t_NormalizeMenu "Quit in File" (to write); scenarios gs-file-first, gs-no-quit |
| S06 | `cause:` gershwin-eau-theme (owner's answer): GBMenuRelaunchManager finds Menu through its display's `_MENU_S<n>` selection owner and `_NET_WM_PID`, which both Menus publish, instead of /proc. | Native source | scenario two-displays-relaunch (to write) |
| S07 | `bug:` fixed in the old Menu (ac1f1b9c, MenuDOWorker), plain test on both; the rewrite's one Distributed Objects thread (candidate 9) is the same rule. | Native source | check-crash-stress.sh; t_MenuDOWorker (port as the DO thread's test) |
| S08 | `cause:` libs-back (owner's answer): `XGServer.m` calls `-terminate:` from a signal handler; a self-pipe would fix it. Not Menu; the A/B check keeps SIGKILL after 5 s. | Native source | check-gs-client.sh (stops with SIGKILL after 5 s) |

## Fixes at the cause that need another repository

- Q435: libs-base, `NSRunLoopCommonModes` run as the set of common modes
  instead of a plain mode name. Both Menus gain (every timer and port
  helper could go); fallback: one modes helper in the rewrite.
- Q394: libs-gui, `openURL:` on an application bundle launches it instead
  of opening the directory as a file. Optional; the launcher starts the
  executable either way.
- S06: gershwin-eau-theme, GBMenuRelaunchManager finds the Menu of its own
  display through the `_MENU_S<n>` selection instead of /proc.
- S08: libs-back, `XGServer.m` `terminate()` runs `-terminate:` inside a
  signal handler; handle the signal through a pipe instead.

In this repository but outside Menu, also for the owner: Q447 (libjack in
a helper process, Sound), Q368/Q377 (MenuPrefPane writes the status item
keys and posts the notification), Q391 (one ARC makefile fragment for the
status item bundles).

## Where I disagree with the plan

- Q374: STATUS-ITEMS.md says items that do not fit are hidden from the
  left. The old Menu folds them into an overflow item with a menu, so
  people can still reach them; hiding them would be a regression a user
  notices. Proposed: keep the overflow item, `visible` still YES.
- Q368, Q384: PLAN "A/B setup" says the rewrite writes no key the old Menu
  does not know, but STATUS-ITEMS.md moves visibility and order to
  `StatusItem Visible/Position <name>`. That holds only if the old Menu's
  adapter (status items part 2) reads and writes the same keys before the
  rewrite runs; the cards should say so.
- Q428: the takeover ends only a Menu running the same executable, and the
  rewrite installs as MenuNext. A MenuNext started while Menu runs (for
  example by the session's `MenuImplementation` switch) would leave two
  bars. Proposed: during the A/B period both treat Menu and MenuNext as
  the same program for the takeover.
- Q382: the plan does not mention it; dropping the 10 s live pickup of new
  bundles changes behavior (a new item shows after a rescan notice or a
  restart). I think that is right, since GNUstep cannot unload code and
  replacing loaded files crashed Menu (Q436), but it is the owner's call.

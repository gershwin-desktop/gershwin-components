# Architecture of Menu

This file says how Menu, the desktop's menu bar, is built, so every change
fills in a part of one design instead of growing its own. It rests on
QUIRKS.md (every special case Menu handles, with the reason and the test
that checks it) and on DECISIONS.md (fixes that belong outside `Menu/`,
each with what Menu does until they are made).

Ids in parentheses are QUIRKS rows the design answers.

## 1. Shape

```
        X server            session D-Bus            GNUstep programs (DO)
           |                     |                           |
     +-----v------+       +------v-------+           +-------v--------+
     |  X thread  |       |  main thread |           |   DO thread    |
     |  (Focus,   |       |  (D-Bus via  |           |  (native       |
     |  key grabs)|       |  libdbus     |           |  source: server|
     +-----+------+       |  callbacks)  |           |  and requests) |
           | events       +------+-------+           +-------+--------+
           |                     | events                    | events
           +-------------------> v <-------------------------+
                         +----------------+
                         |  Core (pure)   |  events in, commands out
                         |  BarState,     |
                         |  normalizeMenu,|
                         |  Shortcuts set,|
                         |  QuitPolicy    |
                         +-------+--------+
                                 | commands
              +------------------+-------------------+
              v                  v                   v
          Bar UI (AppKit,     X thread (grab,     sources (activate an
          main thread)        ungrab, activate)   item, ask for a menu)
```

Functional core, thin shell. The shell turns X, D-Bus and Distributed
Objects into events (plain value objects), hands them to the core on the
main thread, and performs the commands the core returns. The core never
touches X, D-Bus, DO or AppKit, so nearly all behavior is tested without
a display (`Tests/Unit`), and the scenarios of `Tests/AB` check the wiring.

## 2. Threads

There are exactly four threads of Menu's own. A thread not listed here
is a bug.

| Thread | Owns | Talks to the others by |
|---|---|---|
| main | AppKit (bar window, dropdowns, panels, status items), the core, D-Bus (libdbus watch, timeout and dispatch-status callbacks added to the main run loop), every timer | posting events to itself; commands to the X and DO threads through their queues |
| X | Menu's own X connection: window tracking (`_NET_ACTIVE_WINDOW`, `_NET_CLIENT_LIST`, properties, StructureNotify and DestroyNotify), key grabs and key events, the hardware keys, sending activation client messages | one `MBEventQueue` to main (a pipe wakes the main run loop); a command queue drained between X events |
| DO | every NSConnection of the native protocol: the server's receive port (`updateMenuForWindow:` and the rest) and the requests Menu sends (`requestMenuUpdateForWindow:`, `activateMenuItemAtPath:`, `validateMenuStateForWindow:`, `refreshedMenuDataForWindow:`, `menuBarDidBeginTracking`), and the media hub's (GSMediaControl served, the native players asked and told) | the same event queue to main; a command queue it runs one after another |
| media hardware | the sound, backlight and radio backends of the media keys (`MBMediaKeys`, an `NSOperationQueue` of width 1): probing the sound devices takes seconds and the mixer tools are not thread safe, so they run one at a time and never on main, X or DO (Q338, Q339) | its own queue; the change notifications go to main with `performSelectorOnMainThread:` |

Rules that follow from it:
- The main thread never waits on X, and on a program only for the moment a
  menu opens, bounded by the two waits of section 7 (an open menu keeps its
  structure, so what the program fills in must be there before). A request with an
  answer (`validateMenuStateForWindow:`) runs on the DO thread with a 2 s
  bound (requests run one after another, so one hung program can delay the
  others by up to 2 s; Q109, Q122, S07); the answer arrives as an event.
  A program that does not answer in time gets its dropdown with the items
  and states the bar has, patched when the answer comes.
- The DO thread never ends: GNUstep keeps a connection per thread, and a
  thread with a connection that ended crashed Menu (S07).
- The X thread is the only one with an X connection of Menu's own. AppKit
  has libs-back's connection on the main thread, which Menu never uses for
  window tracking. Xlib's error handler is process-wide and shared with
  libs-back, so the X thread installs one handler after the backend's that
  drops errors on windows that vanished and chains the rest (Q049-Q058).
  A window that vanishes is a normal event (DestroyNotify), not an error.
- D-Bus runs on the main run loop through libdbus's callbacks, never by
  watching a descriptor by hand (which would need a wakeup back-off, Q135,
  Q172, Q173).

## 3. The menu model

One value type for every protocol, `MBMenuNode` (immutable, `NSCopying`
returns self):

| Field | Type | Notes |
|---|---|---|
| `title` | NSString | mnemonic markers removed by the source |
| `role` | enum | item, separator, submenu, application menu, services, about, quit, hide, hide others, show all, preferences |
| `keyEquivalent`, `modifiers` | NSString, NSUInteger | as AppKit has them; foreign accelerator strings are parsed by their source (Q233-Q237) |
| `shortcutViaMenu` | BOOL | the program wants the key handled by Menu's grab (Q198) |
| `enabled`, `state` | BOOL, NSInteger | on, off, mixed |
| `image`, `stateImages` | NSImage, NSDictionary | from native pushes (Q118, Q129) |
| `children` | NSArray of MBMenuNode | nil for a leaf; an empty array for a submenu not yet filled (Q160-Q166) |
| `token` | id (opaque) | how the source finds the item again to activate it |
| `childrenOnDemand` | BOOL | the source must fill the children before they show (AboutToShow, `refreshedMenuDataForWindow:`) |

Everything that consumes menus uses only this: the bar renders it, search
indexes it, shortcuts are grabbed from it, the inspector reports it.
`MBMenuDiff(old, new)` says whether a change is only of states (patched in
place on the open dropdown) or of structure (rebuilt when no dropdown is
open; Q219, Q221).

`normalizeMenu(node, appInfo) -> node` is the only place
for the menu policies: the application menu named after the program and
what it gathers (becb6327), Quit added or moved (MenuQuitPolicy, edda7a2f,
GNUstep programs without Quit get none), the Info submenu flattened, a
menuless program's added menu, the Hide items. It is a pure function with a
table test, one case per rule (`t_NormalizeMenu`). No source and no view
has special cases for a program.

## 4. Sources

A source turns one protocol into registrations and menus:

```objc
@protocol MBSource
// Called on the main thread by the core's commands.
- (void)requestMenuForWindow:(MBWindowRef *)window;
- (void)activate:(MBMenuNode *)item forWindow:(MBWindowRef *)window;
- (void)fillChildrenOf:(MBMenuNode *)item forWindow:(MBWindowRef *)window;
- (void)refreshStatesForWindow:(MBWindowRef *)window;
@end
```

and posts events: `registered(window or application, generation, client)`,
`menu(window, node)`, `states(window, node)`, `unregistered(...)`,
`clientGone(client)`. Registrations are keyed by (window id, client,
generation), never by window id alone, so a reused window id or a late
unregister of an earlier instance cannot touch the new one (until
GershwinBehaviors.bundle sends a generation, the pid of the connection
stands for it, DECISIONS.md).

| Source | Protocol | Notes |
|---|---|---|
| Native (`MBNativeSource`) | `GSGNUstepMenuServer` / `GSGNUstepMenuClient` over DO (`Sources/Common/GNUStepMenuIPC.h`, the interface GershwinBehaviors.bundle and the toolkit modules implement) | GNUstep programs and GTK and Qt programs through the toolkit modules. Push: the program sends its menu; Menu asks once when a window comes forward. A dead client is noticed by its connection dying and by `MenuProcessIsAlive` (S04). |
| DBusMenu (`MBDBusMenuSource`) | `com.canonical.dbusmenu` plus the registrar `com.canonical.AppMenu.Registrar` | Watches RegisterWindow, NameOwnerChanged and LayoutUpdated instead of polling. One documented fallback: a window whose menu is not exported yet is asked again when its name appears on the bus, and otherwise by the bounded late export retry of section 7 (often while its window is in front, bounded per coming forward), since exporting sends nothing on the bus (S02, Q155). A submenu is filled as it opens: the program is told (AboutToShow, the event "opened"), given a moment, and read again before the submenu shows (`-openSubmenu:forWindow:`, Q168); search only asks for submenus still empty. |
| GMenu (`MBGMenuSource`) | `org.gtk.Menus` / `org.gtk.Actions` | Programs no toolkit module reaches: LibreOffice, and GTK programs in a sandbox (Flatpak) with a menu bar. The properties GTK puts on the window name the bus name and the objects; they are read when a window without menus comes forward. `MBGMenuModel` (pure) keeps the numbered menus and the actions, `MBGMenuSource` asks for them once and applies the Changed signals. A program that names a "submenu-action" brings a submenu up to date only when told that it opens (LibreOffice: check marks, disabled items), so it is told, and of the closing. A sandboxed program's window names a process number of the sandbox, so its menus are registered without one. A program that also pushes its menus or exports a DBusMenu shows those instead. |

Status items of other programs travel over the same DO thread as a second
protocol of the native source (STATUS-ITEMS.md). The toolkit modules send
the appindicator and Qt tray icons of programs without a session bus the same way.

Tray items of other programs (StatusNotifierItem) come over D-Bus on the main run loop like DBusMenu: `MBTrayHost`
(StatusItems/) owns `org.kde.StatusNotifierWatcher` (or registers as a
host of another watcher), reads each item's properties and its DBusMenu
with MBDBus, and makes it an `NSStatusItem` of the host. It reacts to the
item's signals and to NameOwnerChanged only; it adds no timer. The pure
parts (addresses, pixmap choice, icon theme lookup, click mapping, the
watcher's lists) are `MBTrayModel`, tested by `t_Tray`.

The X system tray (System Tray protocol over XEmbed), which programs
without a D-Bus tray use and no toolkit module serves, Wine among them, is `MBXEmbedTray`
(StatusItems/): it owns `_NET_SYSTEM_TRAY_S<screen>` on an X connection of
its own, read on the main run loop, and makes each docked icon a status
item of the host too, whose view holds the program's window in a socket
window of the tray's. The host lays it out like any item, so a new icon
appears at the left end of the items; the view is as wide as the theme
makes an item showing only an icon, so the spacing is the bar's. The
socket follows the view whenever the bar draws there and takes the bar's
pixels as its background; clicks reach the program directly. The pure
parts (messages, `_XEMBED_INFO`, the socket's place, names, pixels) are
`MBXEmbedTrayModel`, tested with the live parts by `t_XEmbedTray`.

## 5. Focus and the bar state

The X thread reports `focus(window, pid, class, names, transientFor,
isDialog, isDesktop, isMenuWindow)` after the queued X events are drained,
so a burst of active-window reports collapses into one without a timer
(no coalescing delay, Q002, Q048). `_NET_ACTIVE_WINDOW` 0
means "no decision yet" until the queue is drained again; the
desktop comes from the desktop window or a click on it, not from 0.

The bar state machine `MBBarState` (pure, tested by `t_BarState`) has the
states nothing, system menu only, window menus, added menu, application
menus; one planner takes a focus event and returns steps. There are no
retry ticks: a window whose menus are not there yet shows its added menu,
and the menus replace it when they are pushed (Q003, Q004).

## 6. Bar UI

One borderless window per screen that shows the bar (primary monitor rules
of `PrimaryMonitor`, `MenuBarGeometry`, `MenuBarLayout` in
`Sources/Common`, all pure and tested). The bar is one opaque view
(`MBBarView`, `MBBarWindow.h`) that draws the background; the titles are a
horizontal `NSMenuView` subclass (`MBBarMenuView`) inside it, transparent,
so the theme draws them as any menu bar's titles; the rounded corners are
drawn after the subviews, on top. The status items strip is part of the
same bar view (Q095: one opaque bar, no stacked opaque views). Dropdowns
are NSMenu panels built from `MBMenuNode` on demand; the bar closes the
panel it opened when tracking ends (Q220) and never replaces a menu while
one is open (Q219, Q221). Keyboard navigation of an open menu
(`MBMenuKeyboard`) and the focus return after it closes (`MBXFocusReturn`)
are tested (`t_MenuTrackingKeyboard`, `t_MenuFocusReturn`). The dock type, states and strut are set before
the window is mapped, again right after (the toolkit sets a type from the
level when it maps), and on every layout; under gershwin-windowmanager the
work area follows without clearing the strut first or reapplying it (Q078,
Q080).

Status items: the host of the status bar library (STATUS-ITEMS.md),
ordered by `autosaveName` keys, overflow into an item with a menu when they
do not fit (Q374).

## 7. Timers

Every timer of Menu, with its reason. A timer not in this table is
a bug; a change that needs a new one adds it here first.

| Timer | Period | Why | Module |
|---|---|---|---|
| Slide-in | 0.016 s steps for 0.3 s, once at start | the bar comes down from above the screen in whole pixels (Q088) | Bar UI |
| Title blink | 0.15 s, once | the title of a menu whose item a key equivalent chose is highlighted for a moment (Q231) | Bar UI |
| Status items slide | 1/60 s for 0.45 s, only while items slide, in the default, event tracking and modal panel modes | items slide to new places when the group changes or a Command-drag ends (Q386) | Status items host |
| Clock | to the next minute (or second when seconds show) | the clock status item | status item |
| Status item refresh | per item, at most once a second, only while shown | battery, CPU, network values that nothing pushes | status items base |
| Media expected state | 2 s, once per command | the state a command asked for shows until the player confirms it | Media status item |
| WLAN own network | 5 s after Create Network, 3 s after Stop Network, once | the access point needs a moment before a read shows it | WLAN status item |
| Build monitor check | the status item refresh at the poll interval, at least 60 s, only while shown and watching | the repositories are asked within the service's hourly limit | Build monitor status item |
| Notification expiry and frames | per bubble, its timeout or 5 s with Hide Automatically; 1/60 s while a bubble moves | the bubbles move to their places and expire | Notifications status item |
| Settings panel focus | 0.05 s and 0.2 s, once each per opening | the window manager settles the panel before it takes the keyboard | Build monitor status item |
| DO request bound | 2 s per request | a hung program must not hold up the others | Native source |
| Server name check | 30 s, on the DO thread, one per name served (the native protocol's and the media control service's) | a name server restart loses the server name and nothing announces it (Q105) | Native source, Media |
| Server registration retry | 2, 4, 8, 16, then every 30 s, on the DO thread, per name, only while the name cannot be had | the name server may not answer yet at login (Q106) | Native source, Media |
| Push gate | 0.1 s for menus, 0.05 s for states, once per burst and window or program, on the DO thread | programs push bursts; the newest push of a burst is shown when its interval ends (Q108) | Native source |
| D-Bus call timeout | 2 s per call (libdbus) | the same for D-Bus programs | D-Bus |
| libdbus timeouts | as libdbus asks | libdbus's own timeouts, through its callback | D-Bus |
| Opening wait, D-Bus | up to 0.5 s for each answer of the program, then up to 0.1 s for the change it announces, on the main thread; a program that let one opening wait in vain is not waited for again until it answers or 10 s have passed | the submenu that opens must show what its program fills in just then; later the shown structure must not change (Q168, Q219) | DBusMenu and GMenu source |
| Press wait, native | up to 0.3 s per press on the bar, on the main thread; the same 10 s rule | as above for programs that rebuild a menu when it is used (Q117) | Native source |
| Late export retry | 0.05 s while the window is in front, for at most 10 s each time it comes forward; otherwise 0.2, 0.4, 0.8, 1.6, 3.2 s, once each per registration; only while its menu is not exported, one retry at a time | a program may register its window (or set its X properties) before it exports the menu, and exporting sends nothing on the bus a source could watch (Q155); while the window is in front the user waits for its menus | DBusMenu source |
| File search debounce | 0.15 s, once per pause in typing | the file search (mdfind) starts only once typing pauses; menus and programs are searched at each key (Q327) | Search |
| Search settle | 0.05 s, once per opening | a focus loss right after the box opens is the window manager settling, not the user leaving (Q307) | Search |
| Force Quit sampling | 1 s, while the panel is open | "not responding" needs a fresh sample; the same tick asks the X thread for the programs with windows (Q290, Q291) | Quit and Force Quit |
| Freed memory release | 3 s after the last activity (the start, a focus report, menus shown), once; rescheduled for the rest of the interval while activity goes on, so at most once per 3 s during a storm and none on a quiet bar | glibc keeps the pages freed below a live block resident; the start and window switches leave about 2 MB and 0.7 MB of them (Q445) | System |
| Instance takeover wait | 0.1 s steps, at most 5 s | the earlier instance must let go of the bar and the names | System |
| Quit bound | 3 s, once, from a quit signal or a lost bar selection | a quit that hangs (a program or the X server not answering) must not keep the display's bar from the new Menu; a second signal ends at once (Q430) | System |
| Power key long press | 5 s, once per press | held that long the power key shuts down without asking (Q407) | System |
| Programs quitting | 0.5 s steps, at most 30 s, during a power action | a pid's end is no event on every system; programs get Filer's 30 s to quit (Q404) | System |
| After Kill | 2 s, once | programs sent TERM go before the power command runs (Q404) | System |
| Power command bound | 8 s, once | a power command still running has the system going down with it (Q405) | System |

No timer waits for menus, polls for programs, rescans windows, reloads
defaults or watches the scale factor: each of those is an event (pushes, X
events, NameOwnerChanged, a notification from the Display pane;
DECISIONS.md "In this repository").  The server name check is the one
check on a period, because no event tells of a name server restart (Q105).
A dead program is noticed by its window's DestroyNotify, by a failed reply
or, before anything is asked of it, by its pid (Q110); never by a poll.

Quitting one program has no timer either: its own
Quit goes to it over its protocol (the DO bound, or the D-Bus call
timeout, above), the Quit Menu adds asks its windows once to close
(WM_DELETE_WINDOW) and never escalates to TERM or KILL (Q281); a program
that does not answer stays until the user ends it with Force Quit. TERM
after a wait is only for the power actions (Programs quitting, After
Kill).

## 8. Modules and files

```
Menu/
  GNUmakefile                     Menu.app, installed to
                                  /System/Library/CoreServices/Applications
  Sources/
    main.m       start, the order of the modules, the lifecycle
    Model/       MBMenuNode (with the menu diff), MBNormalizeMenu
    Core/        MBCore (events in, commands out), MBBarState,
                 MBShortcutSet, MBAppNames (quit and name rules shared)
    X/           MBXThread, MBXFocus, MBXGrabs, MBXErrorTrap, MBXFocusReturn
    DBus/        MBDBus (typed wrapper on libdbus), MBDBusRegistry,
                 MBDBusMenuLayout, MBDBusShortcut, MBDBusMenuSource,
                 MBGMenuModel, MBGMenuSource
    Native/      MBDOThread, MBNativeSource
    BarUI/       MBBarWindow (with MBBarView), MBBarMenuView (the titles
                 and the dropdowns), MBBarController, MBBarSplit,
                 MBMenuKeyboard, MBMenuIcon (the entries' pictures, read
                 when a submenu opens, no timer)
    StatusItems/ the host side of Libraries/StatusBar (MBStatusItemsHost,
                 MBStatusItemsLayout), the trays (MBTrayHost, MBTrayModel,
                 MBXEmbedTray, MBXEmbedTrayModel)
    Search/      MBSearchIndex, MBSearchPanel
    Quit/        MBForceQuitPanel, MBQuitAction, MBRunningApplications
    System/      MBSystemMenu, MBSystemHost, MBSystemCommands (shutdown,
                 restart, sleep), MBAboutPanel, MBPowerKeyDevice,
                 MBTakeover, MBCrashHandler, MBLifecycle
    Media/       MBMediaKeys, MBMPRIS, MBMediaHub (native players,
                 GSMediaControl)
    Common/      the pure, tested parts that other components share or
                 keep in step with: PrimaryMonitor (also kept in step with
                 Filer), MenuBarGeometry, MenuBarLayout,
                 MenuInspector, MenuQuitPolicy, MenuDesktopEntryNames
                 (the naming and quit rules; MBAppNames only reads the
                 files they decide on), MenuPushGate, MenuProcessLiveness,
                 MenuItemsFolder, AboutComputerInfo, the backlight
                 backends, GNUStepMenuIPC.h
  StatusItems/   the built-in status item bundles (STATUS-ITEMS.md)
  ToolkitModules/ the in-process modules that hand GTK, Qt, Java, Tk and
                 egui menus and GTK and Qt tray icons to Menu (its README)
  Resources/     Icons: the SVG sources of the status items. icons
  Tests/Unit     ObjectTesting tools, one per pure part (built with the
                 tracked GNUmakefile, never with gnustep-tests)
  Tests/AB       scenarios against a running Menu, read through the
                 inspector; also compares two Menu binaries
  Tests/Clients  the stand-in programs and their check scripts
  Tests/Perf     the performance measurements and their baseline
  Tools/         loc.sh (lines of code), tiffpages (the icons' TIFF pages)
```

`Tools/loc.sh` counts the lines of code without tests and tools, so the
growth of a change in code is seen apart from its tests; the status items
and the toolkit modules are counted on their own.

The inspector (`MenuInspector`) is a read-only interface for tests: it
describes the bar's menus, their sources and Menu's event log as property
lists (`implementation` says `Menu`), and `menu-inspect`, the check scripts
and `Tests/AB` read it.

## 9. Instances and settings

- One Menu per display: the DO and D-Bus names and the bar selection
  (`_MENU_S<n>`) are held by one instance. A starting Menu ends the one
  that runs, wherever either was built or installed (Q428).
- User settings live in Menu's defaults domain; the status bar library
  keeps each status item's `StatusItem Visible <name>` and
  `StatusItem Position <name>` there, which MenuPrefPane writes too (Q368,
  Q384).

## 10. Checks for a change

A change is done when the unit tests pass, the scenarios of `Tests/AB`
pass (or a documented improvement says why one differs), no number of
`Tests/Perf` is worse than its baseline, and the build has no warnings.

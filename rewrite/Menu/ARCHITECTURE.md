# Architecture of the rewritten Menu (MenuNext)

This is phase 2 of PLAN.md. It says how the rewrite is built before slice S1
starts, so every slice fills in a part of one design instead of growing its
own. It rests on QUIRKS.md (every row has a disposition; the reasons are in
`inventory/dispositions-*.md`), on the refinements in PLAN.md "Phase 1
result", and on DECISIONS.md (fixes outside `Menu/`, each with the fallback
used here until the owner answers).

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
a display (`Tests/Unit`), and the A/B suite checks the wiring.

## 2. Threads

There are exactly four threads of Menu's own. A thread not listed here
is a bug.

| Thread | Owns | Talks to the others by |
|---|---|---|
| main | AppKit (bar window, dropdowns, panels, status items), the core, D-Bus (libdbus watch, timeout and dispatch-status callbacks added to the main run loop), every timer | posting events to itself; commands to the X and DO threads through their queues |
| X | Menu's own X connection: window tracking (`_NET_ACTIVE_WINDOW`, `_NET_CLIENT_LIST`, properties, StructureNotify and DestroyNotify), key grabs and key events, the hardware keys, sending activation client messages | one `MBEventQueue` to main (a pipe wakes the main run loop); a command queue drained between X events |
| DO | every NSConnection of the native protocol: the server's receive port (`updateMenuForWindow:` and the rest) and the requests Menu sends (`requestMenuUpdateForWindow:`, `activateMenuItemAtPath:`, `validateMenuStateForWindow:`, `refreshedMenuDataForWindow:`, `menuBarDidBeginTracking`), and the media hub's (GSMediaControl served, the native player asked and told, S9) | the same event queue to main; a command queue it runs one after another |
| media hardware | the sound, backlight and radio backends of the media keys (`MBMediaKeys`, an `NSOperationQueue` of width 1): probing the sound devices takes seconds and the mixer tools are not thread safe, so they run one at a time and never on main, X or DO (Q338, Q339; added by S9) | its own queue; the change notifications go to main with `performSelectorOnMainThread:` |

Rules that follow from it:
- The main thread never waits on X, and on a program only for the moment a
  menu opens, bounded by the two waits of section 7 (an open menu keeps its
  structure, so what the program fills in must be there before). A request with an
  answer (`validateMenuStateForWindow:`) runs on the DO thread with a 2 s
  bound (requests run one after another, so one hung program can delay the
  others by up to 2 s; Q109, Q122, S07); the answer arrives as an event.
  A program that does not answer in time gets its dropdown with the items
  and states the bar has, patched when the answer comes.
- The DO thread never ends (the old Menu crashed when a thread with a
  connection ended, S07; `MenuDOWorker` in the old Menu is the first step).
- The X thread is the only one with an X connection of Menu's own. AppKit
  has libs-back's connection on the main thread, which Menu never uses for
  window tracking. Xlib's error handler is process-wide and shared with
  libs-back, so the X thread installs one handler after the backend's that
  drops errors on windows that vanished and chains the rest (Q049-Q058).
  A window that vanishes is a normal event (DestroyNotify), not an error
  (candidate 3).
- D-Bus runs on the main run loop through libdbus's callbacks, never by
  watching a descriptor by hand (that made the old Menu need its wakeup
  back-off, Q135, Q172, Q173).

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
| `childrenOnDemand` | BOOL | the source must fill the children before they show (AboutToShow, `refreshedMenuDataForWindow:`; candidate 6) |

Everything that consumes menus uses only this: the bar renders it, search
indexes it, shortcuts are grabbed from it, the inspector reports it.
`MBMenuDiff(old, new)` says whether a change is only of states (patched in
place on the open dropdown) or of structure (rebuilt when no dropdown is
open; Q219, Q221).

`normalizeMenu(node, appInfo) -> node` (PLAN candidate 7) is the only place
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
unregister of an old instance cannot touch the new one (candidate 4; until
GershwinBehaviors.bundle sends a generation, the pid of the connection
stands for it, DECISIONS.md).

| Source | Protocol | Notes |
|---|---|---|
| Native (`MBNativeSource`) | `GSGNUstepMenuServer` / `GSGNUstepMenuClient` over DO (`Menu/GNUStepMenuIPC.h`, kept as is so GershwinBehaviors.bundle and the toolkit modules work unchanged) | GNUstep programs and GTK and Qt programs through the toolkit modules. Push: the program sends its menu; Menu asks once when a window comes forward (candidate 1). A dead client is noticed by its connection dying and by `MenuProcessIsAlive` (S04). |
| DBusMenu (`MBDBusMenuSource`) | `com.canonical.dbusmenu` plus the registrar `com.canonical.AppMenu.Registrar` | Watches RegisterWindow, NameOwnerChanged and LayoutUpdated instead of polling. One documented fallback: a window whose menu is not exported yet is asked again when its name appears on the bus, and otherwise by the bounded late export retry of section 7 (often while its window is in front, bounded per coming forward), since exporting sends nothing on the bus (S02, Q155, R1). A submenu is filled as it opens: the program is told (AboutToShow, the event "opened"), given a moment, and read again before the submenu shows (`-openSubmenu:forWindow:`, Q168); search only asks for submenus still empty (candidate 6). |
| GMenu (`MBGMenuSource`) | `org.gtk.Menus` / `org.gtk.Actions` | Programs no toolkit module reaches: LibreOffice, and GTK programs in a sandbox (Flatpak) with a menu bar. The properties GTK puts on the window name the bus name and the objects; they are read when a window without menus comes forward. `MBGMenuModel` (pure) keeps the numbered menus and the actions, `MBGMenuSource` asks for them once and applies the Changed signals. A program that names a "submenu-action" brings a submenu up to date only when told that it opens (LibreOffice: check marks, disabled items), so it is told, and of the closing. A sandboxed program's window names a process number of the sandbox, so its menus are registered without one. A program that also pushes its menus or exports a DBusMenu shows those instead. |

Status items of other programs (PLAN "Status items" part 4) travel over the
same DO thread as a second protocol of the native source.

Tray items of other programs (StatusNotifierItem, PLAN "Status items"
part 5) come over D-Bus on the main run loop like DBusMenu: `MBTrayHost`
(StatusItems/) owns `org.kde.StatusNotifierWatcher` (or registers as a
host of another watcher), reads each item's properties and its DBusMenu
with MBDBus, and makes it an `NSStatusItem` of the host. It reacts to the
item's signals and to NameOwnerChanged only; it adds no timer. The pure
parts (addresses, pixmap choice, icon theme lookup, click mapping, the
watcher's lists) are `MBTrayModel`, tested by `t_Tray`.

The X system tray (System Tray protocol over XEmbed), which programs
without a D-Bus tray use, Wine among them, is `MBXEmbedTray`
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
(replaces the old 30 ms coalescing, Q002, Q048). `_NET_ACTIVE_WINDOW` 0
means "no decision yet" until the queue is drained again (candidate 2); the
desktop comes from the desktop window or a click on it, not from 0.

The bar state machine is ported from the old Menu's `MenuBarStateMachine`
(pure, tested by `t_MenuBarStateMachine`): states nothing, system menu
only, window menus, added menu, application menus; one planner that takes
a focus event and returns steps. Ported with its tests, then changed only
where QUIRKS dispositions say (no retry ticks: a window whose menus are
not there yet shows its added menu, and the menus replace it when they are
pushed; Q003, Q004).

## 6. Bar UI

One borderless window per screen that shows the bar (primary monitor rules
ported from `PrimaryMonitor`, `MenuBarGeometry`, `MenuBarLayout`, all pure
and tested). The bar is one opaque view (`MBBarView`) that draws the
background; the titles are a horizontal `NSMenuView` subclass
(`MBBarMenuView`) inside it, transparent, so the theme draws them exactly
as for the old Menu's titles and the bar's pixels stay the same; the
rounded corners are drawn after the subviews, on top, as the old Menu's
corner view lay on top. The status items strip joins the bar view in phase
6 (candidate 8, Q095: one opaque bar, no stacked opaque views). Dropdowns
are NSMenu panels built from `MBMenuNode` on demand; the bar closes the
panel it opened when tracking ends (Q220) and never replaces a menu while
one is open (Q219, Q221). Keyboard navigation of an open menu and the
focus return after it closes are ported from `MenuTrackingKeyboard` and
`MenuFocusReturn` (tested). The dock type, states and strut are set before
the window is mapped, again right after (the toolkit sets a type from the
level when it maps), and on every layout; under gershwin-windowmanager the
work area follows without clearing the strut first or reapplying it (Q078,
Q080).

Status items: the host of the status bar library (PLAN "Status items"),
ordered by `autosaveName` keys, overflow into an item with a menu when they
do not fit (Q374).

## 7. Timers

Every timer of the rewrite, with its reason. A timer not in this table is
a bug; a slice that needs a new one adds it here first.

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
| Notification expiry and frames | per bubble, its timeout or 5 s with Hide Automatically; 1/60 s while a bubble moves | the old presenter's bubbles, compiled unchanged | Notifications status item |
| Settings panel focus | 0.05 s and 0.2 s, once each per opening | the window manager settles the panel before it takes the keyboard | Build monitor status item |
| DO request bound | 2 s per request | a hung program must not hold up the others | Native source |
| Server name check | 30 s, on the DO thread, one per name served (the native protocol's, and the media control service's since S9) | a name server restart loses the server name and nothing announces it (Q105) | Native source, Media |
| Server registration retry | 2, 4, 8, 16, then every 30 s, on the DO thread, per name, only while the name cannot be had | the name server may not answer yet at login (Q106) | Native source, Media |
| Push gate | 0.1 s for menus, 0.05 s for states, once per burst and window or program, on the DO thread | programs push bursts; the newest push of a burst is shown when its interval ends (Q108) | Native source |
| D-Bus call timeout | 2 s per call (libdbus) | the same for D-Bus programs | D-Bus |
| libdbus timeouts | as libdbus asks | libdbus's own timeouts, through its callback | D-Bus |
| Opening wait, D-Bus | up to 0.5 s for each answer of the program, then up to 0.1 s for the change it announces, on the main thread; a program that let one opening wait in vain is not waited for again until it answers or 10 s have passed | the submenu that opens must show what its program fills in just then; later the shown structure must not change (Q168, Q219) | DBusMenu and GMenu source |
| Press wait, native | up to 0.3 s per press on the bar, on the main thread; the same 10 s rule | as above for programs that rebuild a menu when it is used (Q117) | Native source |
| Late export retry | 0.05 s while the window is in front, for at most 10 s each time it comes forward; otherwise 0.2, 0.4, 0.8, 1.6, 3.2 s, once each per registration; only while its menu is not exported, one retry at a time | a program may register its window (or set its X properties) before it exports the menu, and exporting sends nothing on the bus a source could watch (Q155); while the window is in front the user waits for its menus, which the old Menu read every 0.1 s after each focus event (R1) | DBusMenu source |
| File search debounce | 0.15 s, once per pause in typing | the file search (mdfind) starts only once typing pauses; menus and programs are searched at each key (Q327) | Search |
| Search settle | 0.05 s, once per opening | a focus loss right after the box opens is the window manager settling, not the user leaving (Q307) | Search |
| Force Quit sampling | 1 s, while the panel is open | "not responding" needs a fresh sample; the same tick asks the X thread for the programs with windows (Q290, Q291) | Quit and Force Quit |
| Freed memory release | 3 s after the last activity (the start, a focus report, menus shown), once; rescheduled for the rest of the interval while activity goes on, so at most once per 3 s during a storm and none on a quiet bar | glibc keeps the pages freed below a live block resident; the start and window switches leave about 2 MB and 0.7 MB of them (DIFFERENCES Memory) | System |
| Instance takeover wait | 0.1 s steps, at most 5 s | the old instance must let go of the bar and the names | System |
| Quit bound | 3 s, once, from a quit signal or a lost bar selection | a quit that hangs (a program or the X server not answering) must not keep the display's bar from the new Menu; a second signal ends at once (Q430) | System |
| Power key long press | 5 s, once per press | held that long the power key shuts down without asking (Q407) | System |
| Programs quitting | 0.5 s steps, at most 30 s, during a power action | a pid's end is no event on every system; programs get the Workspace's 30 s to quit (Q404) | System |
| After Kill | 2 s, once | programs sent TERM go before the power command runs (Q404) | System |
| Power command bound | 8 s, once | a power command still running has the system going down with it (Q405) | System |

No timer waits for menus, polls for programs, rescans windows, reloads
defaults or watches the scale factor: each of those is an event (pushes, X
events, NameOwnerChanged, a notification from the Display pane;
DECISIONS.md "In this repository").  The server name check is the one
check on a period, because no event tells of a name server restart (Q105).
A dead program is noticed by its window's DestroyNotify, by a failed reply
or, before anything is asked of it, by its pid (Q110); never by a poll.

Quitting one program has no timer either, as in the old Menu: its own
Quit goes to it over its protocol (the DO bound, or the D-Bus call
timeout, above), the Quit Menu adds asks its windows once to close
(WM_DELETE_WINDOW) and never escalates to TERM or KILL (Q281); a program
that does not answer stays until the user ends it with Force Quit. TERM
after a wait is only for the power actions (Programs quitting, After
Kill).

## 8. Modules and files

```
rewrite/Menu/
  GNUmakefile                     MenuNext.app, installed next to Menu.app
  Sources/
    Model/       MBMenuNode, MBMenuDiff, MBNormalizeMenu
    Core/        MBCore (events in, commands out), MBBarState (port),
                 MBShortcutSet, MBAppNames (quit and name rules shared)
    X/           MBXThread, MBXFocus, MBXGrabs, MBXErrorTrap
    DBus/        MBDBus (typed wrapper on libdbus), MBDBusMenuSource
    Native/      MBDOThread, MBNativeSource (GNUStepMenuIPC.h shared)
    BarUI/       MBBarWindow, MBBarView, MBBarMenuView, MBBarController,
                 MBDropdown, MBMenuIcon (the entries' pictures,
                 read when a submenu opens, no timer), geometry (shared)
    StatusItems/ the host side of Libraries/StatusBar, the trays (MBTrayHost, MBXEmbedTray)
    Search/      MBSearchIndex, MBSearchPanel
    Quit/        MBForceQuitPanel, quit actions
    System/      MBSystemMenu, About This Computer, shutdown and restart,
                 takeover, crash handler
    Media/       media keys, MPRIS, native player, GSMediaControl
    Inspector/   the read-only interface of R0.3 (same JSON as the old Menu)
  Tests/Unit     ObjectTesting tools, one per pure part
  Tests/AB       the A/B suite (exists)
  Tests/Clients  the stand-ins (exist)
  Tests/Perf     the performance baseline (R0.7)
  Tools/         loc.sh, menu-ab
```

The pure, tested parts both Menus need stay in `Menu/` until the switch
(phase 7) and MenuNext compiles them from there, so each exists once and
a fix reaches both: `PrimaryMonitor` (also kept in step with
gershwin-workspace), `MenuBarGeometry`, `MenuInspector`, and from S2
`MenuQuitPolicy` and `MenuDesktopEntryNames` (the naming and quit rules;
`MBAppNames` only reads the files they decide on); their unit
tests stay in `Menu/Tests/Unit`. They count against the rewrite's budget
(SLICES.md lists them per slice).

Budgets are the PLAN Phase 2 table (about 11,500 lines without status
items and toolkit modules), counted by `Tools/loc.sh`. The toolkit modules
stay in `Menu/ToolkitModules` and are shared by both Menus.

The inspector answers exactly as the old Menu's does (`implementation`
says `MenuNext`), so `menu-inspect`, the check scripts and the A/B suite
read both without change.

## 9. Coexistence with the old Menu

- Installed as `MenuNext.app`; `pgrep -x Menu` still means the old one.
- The same DO and D-Bus names and the same bar selection (`_MENU_S<n>`):
  the two never run at once. The instance takeover treats Menu and
  MenuNext as one program during the A/B period, so starting one ends the
  other (Q428).
- The same defaults domain for user settings; the rewrite writes no key
  the old Menu does not know until the old Menu's status item adapter uses
  the same keys (Q368, Q384).

## 10. Slices

The slices of PLAN.md phases 3 to 5, with the modules each brings:

| Slice | Modules | First A/B scenarios |
|---|---|---|
| S1 | Bar UI (window, view, geometry), Inspector, status items host (empty) | bar background, geometry, primary monitor |
| S2 | X thread, Focus, Core with BarState, App names, the added menu | nomenu-*, desktop, quit-menuless |
| S3 | DO thread, Native source, normalizeMenu (application menu) | gs-*, the GTK and Qt programs of the real tier |
| S4 | Dropdowns, keyboard, activation, Shortcuts | gs-change-menu, menu keyboard, shortcuts |
| S5 | D-Bus, DBusMenu source | dbusmenu-*, chromium |
| S6 | normalizeMenu complete, Quit | gs-file-first, gs-no-quit, gimp |
| S7 | Search | search scenarios |
| S8 | Force Quit, About, system actions, power keys | force-quit |
| S9 | Media | media keys |
| S10 | Takeover, crash handler, startup order | menu-restart, takeover |

A slice is merged when its unit tests pass, its A/B scenarios match the old
Menu (or a documented improvement says why not), no perf number of R0.7 is
worse, the build has zero warnings and the module is within 30 % of its
budget.

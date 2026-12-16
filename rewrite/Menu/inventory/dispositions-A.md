# Dispositions, card R1.1-A

QUIRKS.md sections 1 (Bar state and focus, Q001 to Q048), 2 (Window
scanning and X errors, Q049 to Q068), 3 (Bar window, geometry and drawing,
Q069 to Q099) and 19 (Timers, 75 rows, each named by its `file:line` cell).
Decided from QUIRKS.md, PLAN.md (Phase 1 candidates, Phase 2 modules) and
the old code in `Menu/` (read by symbol name; lines have drifted by up to
ten since c885f157). No session, build or measurement was run for this card.

Test names: a test of the rewrite that ports an old one keeps its set
names: `t_BarState` ports `t_MenuBarStateMachine`, `t_FocusWindows` ports
`t_MenuUtilsWindows`, `t_TransientOwner` ports `t_MenuTransientOwner`,
`t_XErrorTrap` ports `t_MenuXErrorTrap`, `t_BarGeometry` ports
`t_MenuBarGeometry`, `t_BarLayout` ports `t_MenuBarLayout`,
`t_BarBackground` ports `t_MenuBarBackground`; `t_PrimaryMonitor` and
`t_PrimaryMonitorLive` keep their names (the file is shared with another
repository and stays identical). Tests and scenarios marked "new" are to be
written. Scenarios without "real/" are in `Tests/AB/scenarios`.

| Id | Disposition | Module | Test in the rewrite |
|----|-------------|--------|---------------------|
| Q001 | once: GNUstep names no menu when a menu replaced during tracking ends its tracking (libs-gui); the bar state keeps its own tracking flag and treats a nil menu as the bar's end only while tracking. | Bar state | t_BarState ("the end of a menu's tracking") |
| Q002 | model: one X thread reports the active window once per drained event queue (last report wins, XPending is zero), so bursts collapse without a 30 ms timer and no second real switch is dropped. | Focus | switch-burst (new); real/switch-storm |
| Q003 | cause: candidate 1. Sources push registrations (native clients, toolkit modules, registrar calls); the added menu shows at once and is replaced on push, with no retry timer. Old Menu gains: its 1.5 s wait can go. | Bar state | t_BarState ("a window whose menus are awaited"); gs-default; dbusmenu-late-export-600 |
| Q004 | model: push instead of poll. Nothing asks a window again, so no 30 s memory of windows without menus is needed (its use in DBusMenuImporter caused S02). | Bar state | t_BarState ("a window that got no menus lately is not awaited again", rewritten as no asking); dbusmenu-late-export-3000 |
| Q005 | model: one menu model and its diff (Model module); the bar renders only when the model value differs, whatever the focus traffic. | Model | t_MenuDiff ("an equal value is no change", new); Perf storm_cpu_ticks |
| Q006 | cause: candidate 4. Registrations keyed by (window, connection, generation); the native revision needs GershwinBehaviors.bundle (gershwin-eau-theme, owner's answer) and the toolkit modules (here); DBusMenu keys by sender name. Old Menu gains. | Native source | t_BarState ("a window id taken over by another program drops the old program's menus"); gs-relaunch-same-window (new) |
| Q007 | model: explicit state. The bar state has a tracking state; a new model value arriving while a menu is open is kept and applied on the tracking-end event, not by a 0.5 s retry. | Bar state | t_BarState ("a menu that changes while tracked", new); gs-change-menu with a menu open (new) |
| Q008 | once: windowless GNUstep programs register application menus under window 0 (classic desktop behavior, programs we do not control); the bar state keys them by program and does not rebuild on repeated FocusIn. | Bar state | t_BarState ("the desktop and programs without windows"); gs-windowless |
| Q009 | model: App names never asks NSWorkspace over Distributed Objects; the native registration carries the program's name, else /proc comm or sysctl. | App names | t_AppNames ("a windowless program's name", new) |
| Q010 | model: one immutable model. Bar UI builds fresh NSMenu objects from MBMenuNode values for each render and never reattaches cached submenus. | Bar UI | t_BarMenuRender ("a node rendered twice", new) |
| Q011 | policy: normalizeMenu adds the command menu and the added application menu, with roles, to a source value that never contains them, so a rebuild cannot duplicate them. | Model | t_NormalizeMenu ("Menu's own menus are added once", new) |
| Q012 | once: the Applications list reads desktop entries and folders we do not control; the command menu is built apart from it, and a failing list leaves the command menu on the bar. | Bar UI | t_CommandMenu ("an unreadable Applications folder", new) |
| Q013 | model: candidate 8. The top level is drawn by one opaque bar view from the model; no NSMenuView is reused or re-pointed at another menu. | Bar UI | gs-change-menu |
| Q014 | model: the Model module's diff compares whole values, not only top-level titles, so "menus changed" is exact. | Model | t_MenuDiff ("a changed submenu item is a change", new) |
| Q015 | open: R0.6 decides whether the GMenu source exists; if it does, the source withholds the "GTK Application" placeholder and empty menus there, nowhere else. | GMenu source | t_GMenuSource ("a placeholder is not a menu", new, only if kept) |
| Q016 | once: gershwin-windowmanager keeps a windowless program behind, so Focus sends `_ACTIVATE_APPLICATION` for its pid (as the Dock does) and the bar state shows its application menus. | Focus | t_MenuApplicationActivation (port); gs-windowless relaunched (new); real/terminal-windowless |
| Q017 | model: functional core. Facts are gathered once per event as immutable values and the bar state decides on them; no source is asked twice. | Bar state | t_BarState (all sets run on fact values) |
| Q018 | once: dialogs of programs we do not control carry only `WM_TRANSIENT_FOR` (ICCCM); Focus resolves the owner of the same pid, 4 levels, as MenuTransientOwner does. | Focus | t_TransientOwner (both sets); t_BarState ("dialogs and windows used again"); nomenu-dialog; real/gimp-dialog |
| Q019 | model: functional core. Events are queued and decided one at a time; commands run after the decision, so a command cannot re-enter focus handling. | Bar state | real/switch-storm |
| Q020 | model: Bar UI observes no notifications per menu; one observer for tracking end, one bar view drawing the model. | Bar UI | Perf storm_cpu_ticks and rss_kb_after_storm |
| Q021 | once: nothing announces the next frontmost program after a windowless one quits; Focus reports the keyboard focus window (XGetInputFocus, None and PointerRoot as none) as a fact. | Focus | t_BarState ("no active window") |
| Q022 | model: explicit facts. An absent `_NET_ACTIVE_WINDOW` is the value "none" of the focus fact, not an error. | Focus | t_Focus ("an absent active window property", new) |
| Q023 | once: X reports focus on Menu's own windows (search box, menus, popups); the bar state leaves the bar as is for windows of Menu's own pid. | Bar state | t_BarState ("a window of Menu itself leaves the bar as it is") |
| Q024 | once: the window manager focuses the desktop after a program's last window closes (classic desktop rule); the program in front keeps the bar until a desktop click. | Bar state | t_BarState ("the desktop and programs without windows"); real/terminal-windowless |
| Q025 | once: the desktop window names no program; the program in front counts for it. | Bar state | t_BarState ("the desktop and programs without windows"); real/desktop |
| Q026 | once: dialogs of the program shown keep its menus (same pid), for programs whose dialogs name no owner. | Bar state | t_BarState ("dialogs and windows used again") |
| Q027 | policy: the added menu is normalizeMenu's answer for an empty source value; a pushed value replaces it at the next render. | Model | t_NormalizeMenu ("a program without menus gets the added menu", new); t_BarState ("the program's own menus replace the menu Menu added") |
| Q028 | model: as Q005, the menu diff decides; a window without `_NET_WM_PID` costs no rebuild when its value is equal. | Model | t_BarState ("a window that names no program keeps menus that look the same") |
| Q029 | once: a windowless GNUstep program's application menus serve its windows that have none (programs we do not control). | Bar state | t_BarState ("the desktop and programs without windows") |
| Q030 | once: browser popups name no pid and no class (Chromium, not ours); the bar state keeps the menus shown while the program's own are awaited. | Bar state | t_BarState ("a window whose menus are awaited"); dbusmenu-focus-juggle |
| Q031 | policy: candidate 7. normalizeMenu gives a program without menus the added application menu with its name and Quit at once, per MenuQuitPolicy. | Model | t_NormalizeMenu (new); t_MenuQuitPolicy (port, "menus"); nomenu-default |
| Q032 | model: push. A source hands a value or nothing; until a value arrives the bar shows the added menu, never the previous program's menus. | Bar state | t_BarState ("a window comes forward") |
| Q033 | cause: candidate 2. gershwin-windowmanager stops publishing 0 while focus moves inside one program (owner's answer). Fallback once in Focus: 0 is "no decision yet", the desktop comes from an explicit signal. | Focus | t_BarState ("the menus on show stay while a program juggles its windows"); dbusmenu-focus-juggle; dbusmenu-focus-juggle-early |
| Q034 | model: one X thread, one connection, one ordered stream of facts; the two reporting paths that let a late "none" overtake a switch are gone. | Focus | t_BarState ("no active window") |
| Q035 | once: `_ACTIVE_APPLICATION` is the window manager's frontmost program without a window; the bar state shows that program's application menus. | Bar state | t_BarState ("no active window"); gs-windowless |
| Q036 | once: the window manager announces no new frontmost program when a windowless one quits; the bar state follows the keyboard focus window, else the system menu. A window manager fix is listed below. | Bar state | t_BarState ("no active window"); gs-windowless quit (new) |
| Q037 | model: no wait timers (candidate 1), so no late wait end; a push names its window and changes only that window's menus. | Bar state | t_BarState ("one more wait for a window's menus", rewritten as push) |
| Q038 | drop: no wait ends in the rewrite (Q003); a helper window of the program shown keeps its menus by the same-pid rule of Q026. | - | - |
| Q039 | model: Shortcuts grabs keys from the model on show, so no Quit key is taken while awaiting and released later; normalizeMenu decides the added menu. | Shortcuts | t_NormalizeMenu (new); nomenu-default |
| Q040 | model: push. A registration for the frontmost program is an event of the bar state that looks at the active window again. | Bar state | t_BarState ("a program tells Menu about its menus"); real/menu-restart |
| Q041 | model: one X thread reports a focus fact only when it changes, or after a "none" in between (modal return); one tested filter in Focus. | Focus | t_BarState ("active window reports") |
| Q042 | model: candidate 3. Focus selects StructureNotify on the shown window: DestroyNotify clears at once, UnmapNotify of a non-active window clears; no 5 s watchdog poll. Minimized active window keeps its menu. | Focus | t_Focus ("a shown window that goes away", new, from t_MenuWindowWatchdog rules); gs-crash |
| Q043 | once: owner chains of foreign dialogs can loop or reach the root; the walk ends there (port of MenuTransientOwner). | Focus | t_TransientOwner (both sets) |
| Q044 | once: a dialog of a dialog; the owner walk is bounded at 4 levels. | Focus | t_TransientOwner ("the owner whose menus a dialog shows") |
| Q045 | model: explicit state. The tested MenuBarStateMachine is ported as the bar state; the shell only carries out its steps. | Bar state | t_BarState (port of every set) |
| Q046 | model: one X thread, one path, facts deduplicated in Focus (Q041); a switch reaches the bar state once. | Focus | switch-once (new: inspector events per switch) |
| Q047 | model: the core returns one plan per event and the shell carries out only the final state, so a switch builds one menu. | Bar state | t_BarState ("one switch, one plan", new); switch-once (new) |
| Q048 | model: no coalescing delay (Q002), so the switch costs only the menu build. | Focus | Perf switch_ms |
| Q049 | cause: candidate 3. Vanished windows are normal events on the X thread. Xlib keeps one process-wide handler shared with libs-back, so one handler installed after the backend's drops BadWindow and BadDrawable and chains the rest. | Focus | t_XErrorTrap (port) |
| Q050 | model: candidate 3. The X thread alone uses its connection; AppKit uses the backend's; nothing hands a connection to another thread. | Focus | t_Focus ("the X thread owns its connection", new); real/switch-storm |
| Q051 | model: the X thread is a plain thread waiting on its connection's descriptor; no GCD source on the Xlib descriptor. | Focus | Perf idle_wakeups_60s; real/switch-storm |
| Q052 | model: the X thread drains one autorelease pool per event, a rule of its loop. | Focus | Perf rss_kb_after_storm |
| Q053 | model: `_ACTIVE_APPLICATION` is a focus fact of its own; a change of it is an event even when the window stays. | Focus | t_BarState ("no active window"); gs-windowless with two programs (new) |
| Q054 | model: push instead of poll; the X thread follows PropertyNotify of `_NET_ACTIVE_WINDOW` on the root. | Focus | Perf idle_wakeups_60s |
| Q055 | once: the window manager names a window active before it is mapped; Focus treats an unviewable active window as none and rechecks on its MapNotify. A window manager fix is listed below. | Focus | t_Focus ("active before mapped", new); nomenu-default |
| Q056 | model: candidate 3. Only StructureNotifyMask on tracked windows; property traffic of program windows never wakes Menu. | Focus | Perf idle_wakeups_60s |
| Q057 | once: XGetWindowAttributes fails while the window manager reparents; Focus trusts the active window the window manager named. | Focus | t_Focus ("unreadable attributes during reparenting", new) |
| Q058 | cause: candidate 2. gershwin-windowmanager never makes unmanaged helper windows active (owner's answer). Fallback once in Focus: the real-window filter, with the rejecting cases tested. | Focus | t_FocusWindows (port, plus rejecting cases, new); nomenu-helper-windows |
| Q059 | once: Xlib allows one thread per connection; the X thread waits with poll() on its descriptor and a wake pipe, so stopping needs no second connection and no 2 s wait. | Focus | t_Focus ("the X thread stops at once", new) |
| Q060 | once: foreign dialogs are told by window type, `WM_TRANSIENT_FOR` and modal state (EWMH, ICCCM). The `WM_CLASS` substring rule stays only if a real program needs it (real tier). | Focus | t_FocusWindows ("a dialog window", new); nomenu-dialog |
| Q061 | once: the desktop is the window of type `_NET_WM_WINDOW_TYPE_DESKTOP` (EWMH); Focus recognizes it among all listed types. | Focus | t_FocusWindows (`findDesktopWindow`, plus `isDesktopWindow`, new); real/desktop |
| Q062 | open: the real-program tier compares desktop-entry names (App names) for GIMP, Inkscape, LibreOffice, TextEdit with the class table; only names that still differ keep a table entry. | App names | t_AppNames ("names by WM_CLASS", new); nomenu-class; nomenu-desktop-entry |
| Q063 | once: Xlib rule. WM_CLASS strings from XGetClassHint are freed each with XFree, never with XFreeStringList. | Focus | t_FocusWindows ("names a window by its WM_CLASS class") |
| Q064 | bug: Status inverted against Success (fixed in the old Menu, 6e781e1c, 0193e231). The rewrite's test of a live window being valid and mapped is plain, passing on both. | Focus | t_FocusWindows ("valid, mapped, real window") |
| Q065 | model: candidate 3. One X thread with its own connection; no cross-thread interleaving can make a request fail spuriously. | Focus | real/switch-storm |
| Q066 | once: X semantics. Visibility is IsViewable (an ancestor unmapped hides it), not IsMapped. | Focus | t_FocusWindows ("an unmapped window is still valid") |
| Q067 | once: the one root scan at start skips override-redirect and InputOnly windows; later windows are learned from events. | Focus | t_FocusWindows ("getAllWindows lists the mapped top-level windows") |
| Q068 | once: many windows (older GNUstep, plain X) set no `_NET_WM_PID`; the pid fact has an explicit unknown value. | Focus | t_BarState ("a window that names no program keeps menus that look the same") |
| Q069 | once: NSMenuView keeps its menu unretained (libs-gui); Bar UI keeps a strong reference to every menu object it shows until it stops showing it. | Bar UI | t_BarMenuRender ("a replaced menu stays alive while shown", new) |
| Q070 | once: the toolkit puts the top pixel row above the bar's views (libs-back); the point is moved half a pixel inside, port of the tested function. | Bar UI | t_BarGeometry ("a point of that row"); bar-top-row-click (new) |
| Q071 | model: candidate 8. One opaque bar view draws background and items in one pass from one model value; no flush juggling around swaps or D-Bus work. | Bar UI | t_BarBackground (port); A/B pixels of every scenario |
| Q072 | once: titles wider than the screen; the tested MenuBarLayout is ported (titles keep priority, status items collapse first, ">>" overflow). | Bar UI | t_BarLayout (port); bar-overflow (new) |
| Q073 | open: R0.7 (start_to_bar_ms, rss_kb_start) and first-open latency decide between decoding icons when a submenu first opens (no timer) and the batch queue of today. | Bar UI | Perf start_to_bar_ms; t_CommandMenu ("icons are read when the submenu opens", new) |
| Q074 | once: the toolkit moves every window by the monitor's shift on a screen change (libs-gui); the bar window opts out and only Bar UI places it. | Bar UI | screen-change (new) |
| Q075 | once: the screen list lags RandR and index 0 is not always primary (libs-back); PrimaryMonitor is ported unchanged, its rules read from the server. | Bar UI | t_PrimaryMonitor; t_PrimaryMonitorLive; check-primary-monitor-sync.sh |
| Q076 | once: libs-back uses a monitor's DPI only with mixed scales; Bar UI lays out at the scale the toolkit draws with (port of MenuBarScaleForMonitor). | Bar UI | t_BarGeometry (`MenuBarScaleForMonitor`); screen-change mixed scale (new) |
| Q077 | once: Bar UI gets its X window from the display server's window device after the window exists, and sets struts only then. | Bar UI | bar-strut (new) |
| Q078 | open: whether gershwin-windowmanager recomputes the work area on one strut property change; a screen-change scenario under it decides. If not, clearing first stays in Bar UI and the fix is proposed. | Bar UI | screen-change (new) |
| Q079 | model: candidate 11. The strut is a pure function of the screen layout and bar geometry, never of where the window currently is. | Bar UI | t_PrimaryMonitor (strut values); t_BarGeometry |
| Q080 | open: A85. Set struts once before mapping and check `_NET_WORKAREA` under gershwin-windowmanager in a start scenario; the five reapplies stay only if some window manager in CI needs them. | Bar UI | bar-strut (new) |
| Q081 | once: EWMH rule. The bar window is of type dock, sticky, skipping taskbar and pager, at main menu level plus one. | Bar UI | bar-strut (new: reads the properties) |
| Q082 | model: the status items host lays out from the bar geometry in one pass on every change; no pinned right edge is stored. | Status items host | t_StatusItemLayout ("the last item ends at the bar's right edge", new) |
| Q083 | once: a hidden NSMenu panel keeps the device size of its last layout (libs-gui); Bar UI lays hidden dropdowns out again on a scale change. | Bar UI | scale-change-dropdown (new) |
| Q084 | cause: the Display pane (this repository) posts a distributed notification after storing GSScaleFactor; Bar UI listens instead of polling each second. Old Menu gains. | Bar UI | scale-change (new) |
| Q085 | model: the X thread selects RandR events and every one recomputes geometry from the server, last wins; no 0.5 s re-run. screen-change decides whether the backend's stale height still needs one re-placement. | Bar UI | screen-change (new) |
| Q086 | once: NSWindow skips an equal frame although the screen grew (libs-gui); Bar UI places the window directly then. | Bar UI | screen-change primary moved down (new) |
| Q087 | model: the main thread receives work only through run loop sources and timers, never the main dispatch queue, which does not drain before the run loop on FreeBSD. | Bar UI | CI start scenario on FreeBSD (gs-default) |
| Q088 | once: libs-back truncates fractional positions and NSWindow skips near-equal frames; the slide-in moves in whole pixels (port of MenuBarSlideInTop). | Bar UI | t_BarGeometry (`MenuBarSlideInTop`) |
| Q089 | model: RandR events are selected before the first geometry read, so no change can fall between reading and subscribing. | Bar UI | screen-change-at-start (new) |
| Q090 | once: some drivers stall on XRRGetScreenResources; PrimaryMonitor uses the Current variant (port unchanged). | Bar UI | t_PrimaryMonitorLive |
| Q091 | once: Xlib caches the root size per connection; PrimaryMonitor reads it with XGetGeometry (port unchanged). | Bar UI | t_PrimaryMonitorLive ("root size") |
| Q092 | once: guessing the whole screen puts panels on the wrong monitor; PrimaryMonitor's abort stays as in the shared file. | Bar UI | t_PrimaryMonitor |
| Q093 | once: EWMH measures struts from the root edges; whole pixels rounded outward within the panel's own range (port). | Bar UI | t_PrimaryMonitor ("a fractional panel extent rounds outward") |
| Q094 | once: the bar's height follows the scale, its width the monitor's device width; port of the tested geometry. | Bar UI | t_BarGeometry |
| Q095 | cause: candidate 8, one opaque bar view painting its whole bounds. A libs-gui fix (opaque ancestor background for subview redraws) is optional, owner's answer. Old Menu already fixed (60095c93). | Bar UI | t_BarBackground (port) |
| Q096 | model: candidate 8. The bar window's content view is the opaque bar view; no `-[NSView window]` exchange and no wrapping hook. | Bar UI | t_BarBackground (port) |
| Q097 | once: NSMenu keeps a window device per panel (libs-gui); Bar UI makes menu panels one-shot so a closed menu gives its device back. | Bar UI | Perf rss_kb_after_storm; t_BarMenuRender ("menu panels are one-shot", new) |
| Q098 | model: no corners view above the bar; the one bar view draws the corners and takes every hit of its bounds. | Bar UI | t_BarGeometry ("a point of that row"); bar-top-row-click (new) |
| Q099 | drop: covered by Q072 (same layout rule). | - | - |
| AppMenuWidget.m:409 (`performSelectorOnMainThread` setupInitialMenu) | model: no such call. The first focus fact from the X thread is the bar state's first event; the system menu is the initial state. | Bar state | gs-default |
| AppMenuWidget.m:457 (`performSelector:afterDelay:inModes:` endTitleBlink) | once: kept in Bar UI, 0.15 s highlight of the title after a shortcut chose an item (visible feedback). | Bar UI | t_BarMenuRender ("a shortcut highlights its title", new) |
| AppMenuWidget.m:484 (NSTimer, once) | model: no timer. The desktop program pushes its menus when it starts (candidate 1). | Native source | real/desktop |
| AppMenuWidget.m:501 (NSTimer, once, repeated up to 15 times) | model: no timer, as AppMenuWidget.m:484. | Native source | real/menu-restart |
| AppMenuWidget.m:578 (NSTimer, once) | model: no timer; bursts collapse per drained X event queue (Q002). | Focus | switch-burst (new) |
| AppMenuWidget.m:771 (`performSelectorOnMainThread` refreshMenuStateOnMain) | model: no call. Native clients push states, the DO thread hands them over; nothing pre-warms on a switch (candidates 1, 9). | Native source | gs-change-menu |
| AppMenuWidget.m:822 (NSTimer, once, up to 15 times) | cause: candidate 1, no timer. The added menu shows at once and pushed menus replace it (Q003). | Bar state | dbusmenu-late-export-600 |
| AppMenuWidget.m:894 (`afterDelay`) | model: no timer. The pending value is applied on the tracking-end event (Q007). | Bar state | t_BarState ("a menu that changes while tracked", new) |
| AppMenuWidget.m:1777 (`afterDelay`) | once: kept in Bar UI, next run loop turn after tracking ends, because GNUstep leaves the first-level panel mapped and tears it down inside its own tracking loop (libs-gui). | Bar UI | open-menu-close (new) |
| AppMenuWidget.m:2330 (`afterDelay`, repeated) | open: as Q073; the batch pause exists only if lazy decoding per submenu loses on R0.7. | Bar UI | Perf start_to_bar_ms |
| AppMenuWidget.m:2341 (`afterDelay`) | open: as Q073; with lazy decoding when a submenu opens there is nothing to wait for while tracking. | Bar UI | Perf start_to_bar_ms |
| AppMenuWidget.m:2926 (`afterDelay`) | model: no timer. The power-action confirmation opens on the tracking-end event of Bar UI, not after 0.3 s. | System | power-confirm (new) |
| MenuController.m:286 (`afterDelay` rearm) | model: no timer. The D-Bus module watches the bus descriptor through libdbus watch functions on the main run loop and dispatches until empty; no rearm back-off. | D-Bus | Perf idle_wakeups_60s |
| MenuController.m:320 (NSTimer, repeats); MenuController.m:320 | model: no timer. The bus descriptor is always watched on the run loop; a failing watch is a startup error, not a reason to poll. | D-Bus | Perf idle_wakeups_60s |
| MenuController.m:849-854 (`afterDelay`) | model: no timer; every RandR event recomputes geometry from the server (Q085). | Bar UI | screen-change (new) |
| MenuController.m:924 (`afterDelay`) | once: kept in System, the wrong-menu-style alert runs after launch, since its modal loop would hold up startup. | System | t_System ("the menu style alert after launch", new) |
| MenuController.m:965 (NSTimer, repeats, profiling builds only) | drop: profiling only; Tests/Perf measures CPU from outside the process. | - | - |
| MenuController.m:1070 (NSTimer, once) | once: kept in Shortcuts, 5 s long press of the power key shuts down (the press duration is the rule). | Shortcuts | t_MenuPowerKey (port) |
| MenuController.m:1121 (`afterDelay`) | model: no timer. The power-key confirmation opens on the tracking-end event, or at once when no menu is open. | System | power-confirm (new) |
| MenuController.m:1243 (`poll` timeout in the evdev thread) | model: no timeout. The power-key reader polls its device and a wake pipe, so stopping wakes it at once. | Shortcuts | t_MenuPowerKey ("stops at once", new) |
| MenuController.m:1517-1521 (`afterDelay` x5) | open: as Q080; struts set once before mapping unless a start scenario shows a window manager that needs the reapplies. | Bar UI | bar-strut (new) |
| MenuController.m:1577 (NSTimer, once) | model: no start timer. The slide-in animation timer itself (MenuController.m:2045) starts the slide on its first tick (Q087). | Bar UI | gs-default |
| MenuController.m:1596 (NSTimer, repeats) | cause: no poll. The Display pane (this repository) posts a notification after storing GSScaleFactor (Q084); old Menu gains. | Bar UI | scale-change (new) |
| MenuController.m:1790 (NSTimer, repeats) | model: no watchdog. DestroyNotify and UnmapNotify on the X thread clear a gone window (Q042, candidate 3). | Focus | gs-crash |
| MenuController.m:2017 (NSTimer, repeats; never reached, `createTimeMenu` returns early) | drop: dead code; the clock is a status item. | - | - |
| MenuController.m:2045 (NSTimer, repeats) | once: kept in Bar UI, the slide-in animation at about 60 Hz for 0.3 s (a visible feature), whole pixels (Q088). | Bar UI | t_BarGeometry (`MenuBarSlideInTop`) |
| MenuApplication.m:43 (`alarm`) | once: kept in System, forced exit 3 s after a termination signal, so a hung cleanup cannot hold up logout or takeover. | System | t_System ("a hung cleanup ends in 3 s", new) |
| WindowMonitor.m:398-400 (sleep loop) | model: no sleep loop. The X thread is woken by its pipe and joined (Q059). | Focus | t_Focus ("the X thread stops at once", new) |
| main.m:84-88 (`usleep`) | open: whether GNUstep's run returns for a program whose only window is borderless; S1 checks it. If it does, one plain loop without a back-off sleep stays in System. | System | gs-default |
| GSWeakTimer.m:20-45 (any interval) | drop: dead code, nothing uses GSWeakTimer. | - | - |
| DBusConnection.m:128 | once: kept in the D-Bus module, signals delivered on the next run loop pass because libdbus must not be re-entered from inside its dispatch. | D-Bus | t_DBus ("a handler that calls back into the bus", new) |
| DBusMenuImporter.m:102, :122 | model: no timer. NameOwnerChanged and DestroyNotify end registrations (candidates 1, 3). | DBusMenu source | dbusmenu-default (program exits, new step) |
| DBusMenuImporter.m:432 | open: candidate 1 allows one documented fallback for programs that set properties before exporting; the real tier (Chromium, Electron) decides whether it is needed. S02's check is required either way. | DBusMenu source | dbusmenu-late-export-600; dbusmenu-late-export-3000 |
| DBusMenuImporter.m:546 | once: programs we do not control send LayoutUpdated in bursts; DBusMenu source keeps one GetLayout in flight and one pending, so a burst costs two calls and needs no timer. | DBusMenu source | dbusmenu-layout-update |
| DBusMenuImporter.m:637 | model: no timer. A RegisterWindow is a registry update; the bar state looks again only when the window is the active one. | DBusMenu source | dbusmenu-default |
| GNUStepMenuImporter.m:73 | model: no gate timer. The DO thread hands the latest value per registration to the main thread; faster values replace one another (candidate 9). | Native source | gs-change-menu; Perf storm_cpu_ticks |
| GNUStepMenuImporter.m:330 | model: no timer. Connection death on the DO thread and DestroyNotify end registrations (candidates 3, 9). | Native source | gs-crash |
| GNUStepMenuImporter.m:406 | drop: the first check is covered by GNUStepMenuImporter.m:542. | - | - |
| GNUStepMenuImporter.m:422 | drop: registration happens after instance takeover ends the old Menu (System); a failure is retried by the check of GNUStepMenuImporter.m:542. | - | - |
| GNUStepMenuImporter.m:542 | once: kept in Native source, a 30 s check of the server name on the DO thread, since the name server gives no notice of its restart. | Native source | t_NativeSource ("the name is registered again", new) |
| GNUStepMenuImporter.m:1209 | model: no timer. A registration of the active window is an event of the bar state at once (candidate 1). | Native source | gs-default |
| GNUStepMenuActionHandler.m:158 | model: no sleep. Activation goes through the registration's connection on the DO thread (candidate 9); the main thread never waits for a name lookup. | Native source | gs-slow-menu |
| ToolkitModules/core/bridge.m:186 | cause: candidate 1. Menu posts a distributed notification when its server starts and the toolkit modules (this repository) reconnect on it instead of checking every 2 s; old Menu gains. | Native source | real/menu-restart |
| ToolkitModules/core/bridge.m:15, :130-132 | once: kept in the toolkit modules, a 0.5 s bound on calls into Menu so the program's interface thread never hangs on Menu. | Native source | ToolkitModules tests (existing) |
| ToolkitModules/core/poller.c:161 | once: kept in the toolkit modules, 500 ms checks for Qt and GTK 4, which give plain C no change signal; Menu has no timer for them. | Native source | Perf idle_wakeups_60s (module side) |
| ToolkitModules/core/mainsync.c:56-93 | once: kept in the toolkit modules, 250 ms bound on waiting for the program's main thread (fixed for S01). | Native source | ToolkitModules/tests/Unit/t_MainSync |
| ToolkitModules/gtk/module.c:474 | once: kept in the GTK module, 100 ms debounce, as GTK changes a menu item by item. | Native source | ToolkitModules tests (existing) |
| ToolkitModules/gtk/module.c:732 | cause: as ToolkitModules/core/bridge.m:186; the module re-pushes on Menu's start notification, not every 2 s. | Native source | real/menu-restart |
| ForceQuitPanel.m:33, :272-278 | once: kept in Quit and Force Quit, 1 s refresh only while the panel is open; no portable notice of other processes ending. | Quit and Force Quit | t_ForceQuitList (new) |
| ForceQuitPanel.m:39, :321-325 | once: kept in Quit and Force Quit, 2 s CPU sampling while the panel is open; CPU use has no notification. | Quit and Force Quit | t_ProcessHogMonitor (port) |
| ForceQuitPanel.m:317 | once: kept in Quit and Force Quit, the second reading 0.7 s after opening, off the main thread, so hogs are marked soon after the panel opens. | Quit and Force Quit | t_ProcessHogMonitor (port) |
| SystemActions.m:19 | once: kept in System, 30 s for programs to quit before a power action goes on (session rule). | System | t_SystemActions ("the grace period", new) |
| SystemActions.m:228 | once: kept in System, an 8 s bound on a power command Menu starts. | System | t_SystemActions ("a power command that hangs", new) |
| SystemActions.m:318 | drop: covered by SystemActions.m:407, which waits for the killed pids to go. | - | - |
| SystemActions.m:407 | once: kept in System, 0.5 s poll of the pids being closed; no portable notice of an unrelated process ending. | System | t_SystemActions ("closing programs", new) |
| MenuInstanceTakeover.m:91-96 | once: kept in System, 100 ms poll up to 2 s for the old Menu to exit (not our child, no portable notice). | System | t_MenuInstanceTakeover (port) |
| X11ShortcutManager.m:305-316, :458-469 | model: no key thread to join. Key grabs run on the one X thread (candidate 3). | Shortcuts | t_Shortcuts ("grabs follow the model", new) |
| X11ShortcutManager.m:423 | model: no deferred call. The X thread applies grabs and ungrabs from each model value in one pass. | Shortcuts | t_Shortcuts ("grabs follow the model", new) |
| X11ShortcutManager.m:1147 | model: no select timeout; the X thread's wake pipe stops it (Q059). | Shortcuts | t_Focus ("the X thread stops at once", new) |
| X11ShortcutManager.m:1154 | model: no key thread; X thread errors go through the one error trap (Q049). | Shortcuts | t_XErrorTrap (port) |
| X11ShortcutManager.m:1248, :1252 | model: no key thread to back off; the X thread's event handling catches per event. | Shortcuts | real/switch-storm |
| ActionSearch.m:493 | open: a search-focus scenario under gershwin-windowmanager decides whether focusing on the box's MapNotify replaces the three timed tries. | Search | search-focus (new); t_ActionSearchFocus (port) |
| ActionSearch.m:501 | open: as ActionSearch.m:493. | Search | search-focus (new) |
| ActionSearch.m:504 | open: as ActionSearch.m:493. | Search | search-focus (new) |
| ActionSearch.m:510 | open: as ActionSearch.m:493; the settle time goes with the timed tries. | Search | search-focus (new) |
| ActionSearch.m:912 | once: kept in Search, 0.15 s typing pause before the file search, which is too costly per keystroke. | Search | t_ActionSearch ("the file search waits for a pause", new) |
| MPRISMediaController.m:40 | once: kept with media control, 1 s bound on a D-Bus call so a stuck player cannot hold anything (asynchronous call timeout). | Shortcuts | t_MPRISMediaController (port) |
| MPRISMediaController.m:46 | model: no worker thread. MPRIS uses the one D-Bus connection on the main run loop. | Shortcuts | t_MPRISMediaController (port) |
| MPRISMediaController.m:51 | drop: one session bus connection for all of Menu; losing it means the session ended, so no reconnect timer. | - | - |
| MPRISMediaController.m:60 | model: no refresh. NameOwnerChanged and PropertiesChanged on the one connection keep the players known (push). | Shortcuts | t_MPRISMediaController (port) |
| MediaHub.m:22 | cause: Player (this repository) speaks MPRIS or posts its state, so the native-player poll goes; old Menu gains. | Shortcuts | t_MediaHub (port, without the poll) |
| MediaHub.m:32 | drop: goes with the native-player path (MediaHub.m:22); MPRIS calls are bounded by MPRISMediaController.m:40. | - | - |
| MenuExtraManager.m:930 | model: no host tick. A status item changes its button or length and the host lays out then; refresh timers belong to each item. | Status items host | t_StatusItemLayout (new) |
| MenuExtraManager.m:1318 | open: the owner decides whether bundles installed during a session must appear before the next login; if so, one 10 s folder check stays in the host. | Status items host | t_StatusItemBundles (new) |
| GSExtrasMenuView.m:335 | once: kept in the status items host, the 0.45 s slide of the items at 60 Hz (a visible feature), started and stopped with the slide. | Status items host | t_ExtrasMenuViewWidths (port) |

## Fixes at the cause in another repository (owner decides)

1. gershwin-windowmanager: do not publish `_NET_ACTIVE_WINDOW` 0 while
   focus moves inside one program, and never make unmanaged helper windows
   active (candidate 2; Q033, Q058). Fallbacks stay in Focus until it lands.
2. gershwin-windowmanager, optional: publish the active window only once it
   is mapped (Q055), and update `_ACTIVE_APPLICATION` when a windowless
   frontmost program quits (Q036).
3. gershwin-windowmanager, pending measurement: recompute the work area on
   one strut change and read struts set before mapping (Q078, Q080).
4. gershwin-eau-theme (GershwinBehaviors.bundle): the native protocol
   revision of candidate 4 (generation, program name in the registration;
   Q006, Q009) and the push of candidate 1 on the client side. The plan
   calls this "a protocol revision we control on both sides"; the client
   side is in another repository and needs the owner's answer.
5. libs-gui, optional: NSMenuView retains its menu (Q069); the end of
   tracking names a replaced menu (Q001); the first-level panel is closed
   after tracking (AppMenuWidget.m:1777); an equal frame is placed when the
   screen changed (Q086); windows are not moved on a screen change for a
   window that places itself (Q074); hidden panels resized on a scale
   change (Q083); subviews redrawn over their opaque ancestor's background
   (candidate 8, Q095).
6. libs-back, optional: the top pixel row (Q070) and the stale screen height
   and screen list after RandR (Q075, Q085).

In this repository (no owner answer needed, old Menu gains): the Display
pane's notification for GSScaleFactor (Q084, MenuController.m:1596); Menu's
start notification for the toolkit modules (ToolkitModules/core/bridge.m:186,
ToolkitModules/gtk/module.c:732); Player speaking MPRIS or posting its state
(MediaHub.m:22).

## Where I disagree with or refine the plan

- Candidate 3 says every round trip runs inside one error trap on one X
  thread. Xlib's error handler is process-wide and libs-back's connection
  on the main thread shares it, so the rewrite still installs one handler
  after the backend's that drops vanished-window errors and chains the rest
  (Q049); the trap is per connection, as in the old `MenuXErrorTrap`.
- Phase 2 names one X thread but Shortcuts keeps its key grabs on a thread
  of its own today (X11ShortcutManager). For candidate 3 to hold, key grabs
  and power-key reading must be on the X thread or on a thread that never
  talks to X; ARCHITECTURE.md should say which.
- Candidate 2 treats 0 as "no decision yet for one frame". The old Menu's
  30 ms coalescing (Q002, Q048) is the biggest part of switch latency;
  collapsing per drained event queue instead of per time window gives the
  same result without a timer and without dropping a second real switch.
- Candidate 8 (one opaque view) covers the top level only; dropdowns are
  still NSMenu panels, so Q069, Q083, Q097 and AppMenuWidget.m:1777 remain
  as `once:` rows in Bar UI unless libs-gui is fixed.

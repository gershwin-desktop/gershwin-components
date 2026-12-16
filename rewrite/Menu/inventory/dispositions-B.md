# Dispositions, card R1.1-B: QUIRKS sections 4 to 7

Rows Q100 to Q217 of `QUIRKS.md` (native protocol, DBusMenu, org.gtk.Menus,
toolkit modules), one line each, in QUIRKS order. Decided from the old code
(`Menu/`, searched by symbol) and the rows' commits; nothing was built or run.

Notes on the columns:

- Rows whose fate depends on whether the org.gtk.Menus importer stays are
  `open: R0.6` (the measurement of card R0.6, `PROTOCOLS.md`); their Module
  and test say where they go if R0.6 keeps the importer.
- Section 7 is code inside the programs (`Menu/ToolkitModules`). PLAN keeps
  the toolkit modules outside the rewrite's budget and both Menus serve them
  through the same protocol, so "once" there means: stays in
  `ToolkitModules`, unchanged. The Phase 2 table has no module for them; the
  Module column names `Native source`, the Menu side they talk to.
- "DO thread" is PLAN candidate 9: one thread that never ends owns every
  NSConnection of the native protocol, the server's receive port included,
  and hands finished `MBMenuNode` values to the main thread. The old Menu
  has the first step (`MenuDOWorker`, commit ac1f1b9c: probes and lookups
  in turn, 2 s timeout); its server connection is still served on the main
  run loop (`MenuServeConnectionInMenuModes`).
- Tests marked "(to write)" do not exist yet; `t_` names are unit tests of
  the rewrite (`t_MenuBarStateMachine`, `t_MenuPushGate`, `t_MenuDOWorker`,
  `t_DBusMenuLayout`, `t_MenuInfoSubmenu` are ports of the old tests).

| Id | Disposition | Module | Test in the rewrite |
|----|-------------|--------|---------------------|
| Q100 | once: when a native registration and a DBusMenu one name the same window, the native one wins; one precedence rule where the bar picks its source, no per-window cache of the first claimant. Needed while programs may load a toolkit module and a D-Bus appmenu module together. | Bar state | t_MenuBarStateMachine set "a native menu wins over DBusMenu for one window" (to write) |
| Q101 | model: no window-to-protocol map; each source keeps its own registrations, and the bar asks the sources in precedence order every time, so nothing can go stale. | Bar state | t_MenuBarStateMachine set "a source that drops its registration" (to write) |
| Q102 | policy: the application menu (name, About, Quit) comes from normalizeMenu for every source, so no stub menu is merged into a DBusMenu menu. No stub-menu helper exists in this repository (searched); R0.6 confirms no real program sends one. | Model | t_NormalizeMenu set "the application menu of a DBusMenu program" (to write) |
| Q103 | model: sources are told, never probed (candidate 1): a window-0 push is an application registration keyed by client; protocol detection by probing goes. | Native source | t_NativeSource set "an application registration" (to write); gs-windowless |
| Q104 | model: the D-Bus module watches the bus socket once for every user of the bus (DBusMenu source, registrar, other callers), independent of which handlers exist. | D-Bus | t_DBus set "the bus watch" (to write) |
| Q105 | once: the DO thread checks every 30 s that the server name still resolves and registers again if not; no event announces a name-server restart. One listed timer, off the main thread. Drop it if a real check shows the name survives restarts. | Native source | t_NativeSource set "the server name is registered again" (to write) |
| Q106 | once: same place as Q105: a failed registration at start is retried on the DO thread with backoff (2^n s, capped at 30 s); the main thread never waits for the name server. | Native source | t_NativeSource set "registration retried at start" (to write) |
| Q107 | model: the DO thread owns a dedicated server connection; the main thread's default connection is never used for the protocol (candidate 9). | Native source | t_MenuDOWorker (port) |
| Q108 | once: per (registration) coalescing of pushes, newest wins, applied when the interval ends (port MenuPushGate); needed because GNUstep programs push bursts we do not control. Applied on the DO thread before the model reaches the main thread. | Native source | t_MenuPushGate (port); gs-change-menu |
| Q109 | model: pushes are bycopy property lists turned into immutable MBMenuNode values on the DO thread; no proxy object ever reaches the main thread, so no materialization cache (candidates 9, 10). | Native source | t_NativeSource set "menu data to model" (to write) |
| Q110 | model: a registration lives as long as its client connection (connection death seen on the DO thread) and its window (DestroyNotify from the X thread, candidate 3); no 30 s reconcile; windowless clients by connection death or pid liveness. | Native source | gs-crash; check-crash-stress.sh (S04, S07) |
| Q111 | cause: candidate 4, registrations keyed by (window id, client connection, generation); protocol revision in Native source and ToolkitModules (this repository) and GershwinBehaviors.bundle (gershwin-eau-theme, needs the owner's answer); old clients still accepted by pid check. Old Menu gains from the late-unregister guard. | Native source | gs-relaunch-reused-window (to write); t_NativeSource set "a late unregister of an old generation" (to write) |
| Q112 | cause: candidate 5, native clients register the top-level window they map (ToolkitModules here; GershwinBehaviors.bundle in gershwin-eau-theme, owner's answer); no XQueryTree walk or 1 s miss memo for native registrations. Old Menu gains nothing until clients change. | Native source | t_NativeSource set "registration of a child window is refused or resolved once" (to write) |
| Q113 | model: every round trip to a client runs on the DO thread with a bounded timeout (candidate 9), so a hung program never freezes the bar. | Native source | t_MenuDOWorker (port); gs-slow-menu |
| Q114 | model: push instead of poll (candidate 1); a registration for the active window is an event the bar state handles at once, no 0.15 s deferred check. | Bar state | t_MenuBarStateMachine set "a program tells Menu about its menus" (port); gs-slow-menu |
| Q115 | once: application (windowless) registrations keyed by client, one per pid; Menu publishes `_MENU_APPLICATIONS` on the root for the window manager's switcher (a protocol rule shared with it). | Native source | gs-windowless; t_NativeSource set "one application registration per program" (to write) |
| Q116 | model: state updates address items by index path in the program's own tree, applied before normalizeMenu adds Menu's items, so titles never collide and the Info recursion goes. | Native source | t_NativeSource set "state update by index path" (to write) |
| Q117 | once: when tracking begins the DO thread asks refreshedMenuDataForWindow: (protocol rule: programs rebuild some menus when opened) and replaces those submenus in place; no freshness cache. Clients without the method are asked once. | Native source | t_NativeSource set "refreshed submenus" (to write); gs-change-menu |
| Q118 | model: shortcuts are grabbed from the shown model, application registrations included, items flagged shortcut-via-menu routed back through their source; first enabled item wins among equal key equivalents. | Shortcuts | t_Shortcuts set "first enabled item wins" (to write); gs-windowless |
| Q119 | model: the main thread never waits on a connection (candidate 9); state refreshes go to the DO thread with its timeout and the menu opens with the last known state; no TTL or 50 ms throttle. | Native source | gs-slow-menu; t_MenuDOWorker (port) |
| Q120 | once: menuBarDidBeginTracking sent oneway from the DO thread when tracking begins (protocol message); never blocks the bar. | Native source | t_NativeSource set "tracking begins" (to write) |
| Q121 | policy: the Info submenu is flattened to "About <Name>" after the program's index paths are taken (candidate 7, already in becb6327/eb17a5ac). | Model | t_MenuInfoSubmenu (port into t_NormalizeMenu); gs-info-submenu |
| Q122 | model: one DO thread owns every connection and sends activations itself (candidate 9); no per-thread port cache or main-thread send. | Native source | t_MenuDOWorker (port); gs-default (activation) |
| Q123 | model: activations are queued on the DO thread, which looks the client up with its normal timeout; no 5 x 0.2 s sleep on the main thread. | Native source | gs-click-right-after-launch (to write) |
| Q124 | once: every dropped activation logged with item, window and client, in the source that sends it (diagnostic). | Native source | - (log only) |
| Q125 | model: bar menus are built from MBMenuNode and activate through the token, never target/action, so setSubmenu: overwriting the action does not matter. A libs-gui fix is optional (owner's answer). | Bar UI | t_BarMenus set "an item with a submenu keeps its activation" (to write) |
| Q126 | drop: the bug was in MenuProtocolManager's getter; the rewrite has no protocol manager (sources feed one model). | - | - |
| Q127 | model: one immutable model per registration, diffed once against the shown one; nothing is walked as three copies. | Model | t_MBMenuNode set "menu diff" (to write) |
| Q128 | model: a push for the registration on screen is applied by diff in place; it never triggers a focus change or regrab (candidate 1). | Bar state | t_MenuBarStateMachine set "an update of the menu on screen" (to write) |
| Q129 | model: MBMenuNode must carry the item image and state images (missing from the PLAN field list); the native source fills them from the push. | Model | t_MBMenuNode set "images" (to write) |
| Q130 | once: the shared atom and selection names (`_ACTIVE_APPLICATION`, `_ACTIVATE_APPLICATION`, `_MENU_APPLICATIONS`, ...) in one header, as PROTOCOL.md defines them; a protocol rule shared with the window manager and Workspace. | Native source | t_NativeSource set "protocol names" (to write) |
| Q131 | once: the io.github.gershwin-desktop server and client names in the same header (protocol rule shared with GershwinBehaviors.bundle and ToolkitModules). | Native source | t_NativeSource set "protocol names" (to write) |
| Q132 | model: one registration per (window, client); copies under a top-level id do not exist, so an update replaces the only model and the diff decides rebuild or in-place change. | Native source | gs-change-menu |
| Q133 | model: the DO thread's run loop is not blocked by modal panels or tracking (candidate 9); X11 window ids are a protocol rule. Eau's single-cached-menu fallback is theme code to drop (gershwin-eau-theme, owner's answer). | Native source | gs-two-windows |
| Q134 | model: D-Bus is handled on the main run loop through its file descriptor (Phase 2 threads); the bar redraws once after a model change, so no flush juggling. | D-Bus | t_DBus set "the bus watch" (to write) |
| Q135 | cause: the D-Bus module uses libdbus watch, timeout and dispatch-status callbacks, so a readable socket always means work and no back-off or polling is needed; MenuDBusWakeups is not ported. This repository; the old Menu could gain. Confirm with R0.7 idle wakeups. | D-Bus | t_DBus set "no wakeup without a message" (to write); R0.7 idle wakeups |
| Q136 | model: explicit startup order (System) requests the bus names directly before the run loop starts; nothing depends on the main queue being drained. | D-Bus | t_DBus set "names requested at start" (to write) |
| Q137 | cause: the window manager lists the global-menu atoms in its own `_NET_SUPPORTED` (gershwin-windowmanager, owner's answer); until then Focus merges them, never claims to be the window manager, restores them on PropertyNotify with a rate limit. Old Menu gains. | Focus | t_Focus set "supported atoms merged" (to write) |
| Q138 | once: `_UNITY_SUPPORTED`, `_KDE_GLOBAL_MENU_AVAILABLE`, `_UNITY_GLOBAL_MENU` set on the root by the DBusMenu source (through the X thread); Chromium and others check them before exporting. | DBusMenu source | dbusmenu-props-only; real-program tier Chromium |
| Q139 | model: the D-Bus wrapper is asynchronous (pending calls with reply callbacks), so incoming calls are dispatched while a reply is outstanding; no nested dispatch loop. | D-Bus | t_DBus set "a call answered while a reply is pending" (to write); dbusmenu-unregister-during-layout (to write) |
| Q140 | once: object paths registered with a libdbus vtable so method calls are routed during dispatch (libdbus rule: calls without a handler are consumed). | D-Bus | t_DBus set "method calls during dispatch" (to write); dbusmenu-default |
| Q141 | model: no synchronous calls, so no signal arrives inside one; handlers run from normal dispatch on the main run loop. | D-Bus | t_DBus set "signals" (to write); dbusmenu-layout-update |
| Q142 | once: Event sent with the signature the DBusMenu interface defines (int, string, variant, uint32), from typed calls of the wrapper; strict receivers reject other types. | DBusMenu source | t_DBusMenuSource set "event arguments" (to write) |
| Q143 | open: R0.6; org.gtk.Menus Start takes `au`. If kept, the typed wrapper sends the declared signature, no integer guessing. | GMenu source | t_GMenuSource set "start arguments" (to write, if kept) |
| Q144 | once: the wrapper answers unknown methods with UnknownMethod at once (libdbus rule) so callers do not wait 25 s. | D-Bus | t_DBus set "unknown method" (to write) |
| Q145 | once: the registrar name requested with replace-existing and allow-replacement; losing it is a state the inspector shows, not a silent failure. | DBusMenu source | t_DBusMenuSource set "registrar name taken" (to write) |
| Q146 | once: no session bus is not fatal: the D-Bus module reports unavailable and the D-Bus sources do not start (avoids supervisor restart loops). | D-Bus | t_DBus set "no session bus" (to write) |
| Q147 | model: no startup scan; registrations arrive by RegisterWindow once the registrar name is owned, and a focused window without one is looked up lazily (Q152); nothing blocks at start. | DBusMenu source | dbusmenu-default; R0.7 start to bar visible |
| Q148 | model: one dispatch path on the main run loop and no synchronous calls, so the handler cannot be re-entered; no guard flag. | D-Bus | t_DBus set "signals" (to write) |
| Q149 | once: the menu service of a RegisterWindow is its sender's unique name (protocol rule), with the window's `_KDE_NET_WM_APPMENU_SERVICE_NAME` as fallback; no "unknown" placeholder. | DBusMenu source | t_DBusMenuSource set "service of a registration" (to write) |
| Q150 | once: RegisterWindow for window 0 is ignored (no window to key it by). | DBusMenu source | t_DBusMenuSource set "window 0" (to write) |
| Q151 | model: registrations keyed by (window id, unique bus name) and dropped on NameOwnerChanged (candidate 4), so a relaunch with a reused id never sees the old menu. | DBusMenu source | dbusmenu-relaunch-reused-window (to write) |
| Q152 | once: a focused window with only the appmenu X properties and no registration is read from those properties (programs we do not control); GetMenuForWindow of another registrar goes. | DBusMenu source | dbusmenu-props-only |
| Q153 | model: one model per registration, replaced on LayoutUpdated, ItemsPropertiesUpdated and re-registration (candidate 10); no separate cache to invalidate. | DBusMenu source | dbusmenu-layout-update |
| Q154 | drop: the rewrite never introspects a menu service. | - | - |
| Q155 | once: candidate 1's single documented fallback: a program that sets its properties before it exports gets bounded retries in the DBusMenu source; a failed first answer never blocks them (S02). Kept only if R0.8 shows such programs. | DBusMenu source | dbusmenu-late-export-600; dbusmenu-late-export-3000 (S02) |
| Q156 | once: candidate 6: AboutToShow before a childless submenu opens and before search indexes it, in the DBusMenu source only (Electron). | DBusMenu source | t_DBusMenuLayout (port); dbusmenu-children |
| Q157 | policy: a menu that fails to parse leaves only the basic application menu from normalizeMenu; no invented File, Edit, View. | Model | t_NormalizeMenu set "no program menu" (to write); nomenu-default |
| Q158 | once: LayoutUpdated bursts coalesced per registration (one listed timer, 0.4 s or the revision), matching the sender's unique name; Electron sends bursts. | DBusMenu source | dbusmenu-layout-update; t_DBusMenuSource set "layout update bursts" (to write) |
| Q159 | model: registrations are values in the source's state; RegisterWindow and UnregisterWindow only add and remove them, no deferred 0.15 s check object that can outlive its window. | DBusMenu source | dbusmenu-register-storm (to write) |
| Q160 | model: an unregister of the active window's registration is an event; the bar state decides again at once (basic app menu). | Bar state | dbusmenu-unregister-active (to write) |
| Q161 | model: NameOwnerChanged drops a vanished client's registrations and DestroyNotify drops gone windows (candidate 3); no 30 s cleanup. The GTK part follows Q174 (open: R0.6). | DBusMenu source | dbusmenu-exit-without-unregister (to write) |
| Q162 | once: before Event the item is resolved again by its title path in the current layout (programs renumber ids); the old id only when no such item. | DBusMenu source | t_DBusMenuLayout (port, title path sets) |
| Q163 | model: activation goes through the token in MBMenuNode; NSMenuItems are never copied to carry it. | Model | t_MBMenuNode set "activation token" (to write) |
| Q164 | once: Event carries the X server time of the click, not 0 (receivers use it for focus); the Control/Alt swap of a shortcut belongs to Shortcuts. | DBusMenu source | t_DBusMenuSource set "event timestamp" (to write) |
| Q165 | once: typed variant accessors of the wrapper return nothing for a wrong type; misbehaving programs cannot crash the parser. | D-Bus | t_DBus set "wrong variant types" (to write) |
| Q166 | once: DBusMenu properties mapped to MBMenuNode: invisible items left out, enabled=false ignored on items with a submenu (programs disable parents before AboutToShow). | DBusMenu source | t_DBusMenuSource set "item properties" (to write) |
| Q167 | model: bar menus are built from MBMenuNode in one place and sized once after building; no per-source sizing. | Bar UI | t_BarMenus set "key equivalent column" (to write) |
| Q168 | once: same place as Q156: AboutToShow and GetLayout of the submenu before it opens; one path, no refreshedByAboutToShow flags. | DBusMenu source | t_DBusMenuLayout (port); dbusmenu-children |
| Q169 | model: no per-submenu delegates; opening a submenu sends an event through the token to its source. | Bar UI | t_BarMenus set "submenu opens" (to write) |
| Q170 | model: every menu of every source is shown by one presentation path that confines it to the screen. | Bar UI | t_BarMenus set "confined to the screen" (to write) |
| Q171 | drop: the rewrite tracks windows from `_NET_CLIENT_LIST` and DestroyNotify (section 2, card R1.1-A); the XQueryTree path served the GTK scan (Q175) and the 30 s cleanup (Q161). | - | - |
| Q172 | model: with libdbus watch callbacks (Q135) there is no re-arm step that can fail; a watch that cannot be added is reported to the inspector. | D-Bus | t_DBus set "the bus watch" (to write) |
| Q173 | drop: no wakeup back-off in the rewrite (Q135). | - | - |
| Q174 | open: R0.6; if kept: registrations keyed by (window, `_GTK_UNIQUE_BUS_NAME`) and dropped on NameOwnerChanged (candidate 4). | GMenu source | gmenu-relaunch-reused-window (to write, if kept) |
| Q175 | open: R0.6; if kept: read the window's `_GTK_*` properties when it maps or is focused, no 30 s scan. | GMenu source | gmenu-default (to write, if kept) |
| Q176 | open: R0.6; if kept: action paths from the window's `_GTK_APPLICATION_OBJECT_PATH` and `_GTK_WINDOW_OBJECT_PATH`, the path substitution as fallback. | GMenu source | t_GMenuSource set "action paths" (to write, if kept) |
| Q177 | open: R0.6; if kept: Start answers or fails, no Introspect and no "GTK Application" placeholder (the basic app menu stands in, Q015). | GMenu source | gmenu-late-export (to write, if kept) |
| Q178 | open: R0.6; if kept: the D-Bus module owns reconnection for every source; the GMenu source only drops its state. | GMenu source | t_DBus set "connection lost" (to write) |
| Q179 | open: R0.6; if kept: cycle and depth guard in the parser (malformed models from programs we do not control). | GMenu source | t_GMenuSource set "cycles" (to write, if kept) |
| Q180 | open: R0.6; if kept: sections flattened with separators, mnemonic underscores stripped, dict merging, in the parser. | GMenu source | t_GMenuSource set "sections" (to write, if kept) |
| Q181 | open: R0.6; if kept: Start of a submenu's group before it opens, same pattern as Q156. | GMenu source | t_GMenuSource set "lazy groups" (to write, if kept) |
| Q182 | open: R0.6; if kept: keyed by unique name (Q174), so a stale bus name cannot occur. | GMenu source | gmenu-relaunch-reused-window (to write, if kept) |
| Q183 | open: R0.6; if kept: activation through the item's action name in its token, never by title. | GMenu source | t_GMenuSource set "duplicate titles" (to write, if kept) |
| Q184 | open: R0.6; if kept, the Control/Alt transform lives in Shortcuts for every source. | Shortcuts | t_Shortcuts set "control and alt swap" (to write) |
| Q185 | open: R0.6; if kept: action state from DescribeAction/Changed signals, no guessing by name. | GMenu source | t_GMenuSource set "stateful actions" (to write, if kept) |
| Q186 | open: R0.6; appmenu-gtk-module's unity. actions. If kept, prefix mapping in the GMenu source (port GTKActionTarget). | GMenu source | t_GTKActionTarget (port, if kept) |
| Q187 | open: R0.6; if kept, gedit's hard-coded paths go in favor of the window properties (Q176). | GMenu source | t_GTKActionTarget (port, if kept) |
| Q188 | open: R0.6; GTK programs reach Menu through the toolkit module; if the GMenu source stays, click and shortcut share one target resolution there. | GMenu source | t_GTKActionTarget (port, if kept) |
| Q189 | once: the module switches itself off when a symbol or the X11 window function is missing; stays in ToolkitModules (no toolkit headers by design). | Native source | smoke.sh |
| Q190 | once: the in-window menu bar hidden while Menu is reachable, hidden again when the program shows it; ToolkitModules. | Native source | smoke.sh ("MENUBAR VISIBLE False") |
| Q191 | once: Qt's native menu bar switched off before start so Qt does not hand its bar to a D-Bus registrar; ToolkitModules. | Native source | smoke.sh qt5/qt6 |
| Q192 | once: Qt and GTK 4 cannot be watched with signals from plain C, so the module compares a signature every 500 ms in the program; Menu itself never polls (candidate 1). | Native source | t_Gad set "signature" |
| Q193 | once: calls onto the toolkit's main loop bounded at 250 ms, late results discarded (S01 fixed in 5bd0150a); ToolkitModules. | Native source | t_MainSync |
| Q194 | cause: candidate 5: Menu addresses the module with the window id the module registered (keyed registrations, Q111), so the single-live-entry fallback for other ids can go; this repository (Native source and ToolkitModules). Old Menu gains if it adopts the keys. | Native source | t_NativeSource set "requests name the registered window" (to write); toolkit-client (R0.4) |
| Q195 | once: the module drops gone windows and unregisters on destroy; the Menu side drops them on DestroyNotify too (Q110). | Native source | toolkit-client window close (to write) |
| Q196 | once: the bridge re-resolves the server every 2 s and marks itself disconnected on a failed push; a client cannot be told of a name-server or Menu restart. ToolkitModules. | Native source | toolkit-client Menu restart (to write) |
| Q197 | once: 0.5 s timeout on the module's calls to Menu, so an unresponsive Menu never hangs the program; ToolkitModules. | Native source | - (module side; covered by t_Gad build only) |
| Q198 | once: items with a key flagged shortcut-via-menu, Control sent as Command, printable keys only; ToolkitModules. Menu grabs them through Shortcuts (Q118). | Native source | t_Gad sets "accelerators", "menu data for Menu.app" |
| Q199 | once: accelerator text parsed with translated modifier names (GIMP draws its own label); ToolkitModules. | Native source | t_Gad set "accelerator text" |
| Q200 | once: on the BSDs the module tells Foundation the process arguments; a libs-base change could remove it (owner's answer, optional). | Native source | - (BSD CI build) |
| Q201 | once: protocol rule: a client accepts every server message, unknown ones as no-ops (requestApplicationMenuUpdate, menuBarDidBeginTracking); ToolkitModules. | Native source | t_NativeSource set "tracking begins" (to write) |
| Q202 | once: only relevant GTK notify properties trigger a push, debounced 100 ms (hover flips focus properties); ToolkitModules. | Native source | smoke.sh |
| Q203 | once: lazily filled GTK menus filled by show, select, deselect, activate, refreshed when tracking begins (Q117); ToolkitModules. | Native source | smoke.sh ("Recent 1", "REFRESH") |
| Q204 | once: menu bars registered on their window's first map through an emission hook; window id 0 skipped; ToolkitModules. | Native source | smoke.sh gtk2, gtk3 |
| Q205 | once: GTK 2 tear-off items skipped, depth capped at 16; ToolkitModules. | Native source | smoke.sh gtk2 |
| Q206 | once: the module re-pushes when its connection state changes (2 s tick); the Native source also asks every running client to push at start (requestMenuUpdateForWindow), so the tick is a safety net. | Native source | toolkit-client Menu restart (to write) |
| Q207 | once: only enabled leaf items activate, on the main loop, in the module; the Model never sends activation for disabled or submenu items either. | Native source | smoke.sh ("ACTIVATED Open"); t_MBMenuNode set "activation token" (to write) |
| Q208 | once: GTK 4 window action states read from model buttons, app actions from GApplication, hidden-when attributes honored; ToolkitModules. | Native source | smoke.sh GTK 4 case (to write) |
| Q209 | once: the GIO stub loads the core only when GTK 4 runs, never unloaded; ToolkitModules. | Native source | smoke.sh GTK 4 case (to write) |
| Q210 | once: one Qt plugin stub per minor version found by its own anchor symbol; ToolkitModules. | Native source | t_QtStub set "Qt plugin stub" |
| Q211 | once: the module checks QString and vtable layouts on known values and switches off for an unknown Qt; ToolkitModules. | Native source | smoke.sh qt5/qt6 |
| Q212 | once: Qt menus filled on aboutToShow are probed, remembered, refreshed when dynamic; ToolkitModules. | Native source | smoke.sh qt ("Recent 1", "Recent 2") |
| Q213 | once: the first visible QMenuBar below a plain top-level widget is found; ToolkitModules. | Native source | smoke.sh qtplain |
| Q214 | once: Qt mnemonics and tab-separated shortcut hints removed from titles when the module reads them; ToolkitModules. | Native source | t_Gad set "Qt titles" (to write) |
| Q215 | once: privately loaded Qt libraries found by name with RTLD_NOLOAD (language bindings); ToolkitModules. | Native source | smoke.sh qt (PyQt) |
| Q216 | once: Qt 5 and 6 programs reach Menu over the native protocol through the Qt module, no D-Bus; the rewrite's Native source serves it unchanged. | Native source | toolkit-client Qt (R0.4); smoke.sh qt |
| Q217 | once: GTK 2 and 3 programs reach Menu over the native protocol through the GTK module (shortcuts, lazily filled menus, refresh on tracking); the rewrite's Native source serves it unchanged. | Native source | toolkit-client GTK 3 (R0.4); smoke.sh gtk3 |

## Fixes at the cause that need another repository (owner decides)

- gershwin-eau-theme (GershwinBehaviors.bundle): a generation field in
  the native registration, so registrations are keyed by (window id,
  client connection, generation) and a late unregister of an old instance
  is ignored by rule (Q111, candidate 4).
- gershwin-eau-theme (GershwinBehaviors.bundle): register the top-level X
  window the program maps, never a child window, so Menu needs no
  XQueryTree walk (Q112, candidate 5).
- gershwin-eau-theme: drop Eau's "only one cached menu" fallback that sends
  clicks to the wrong window (Q133).
- gershwin-windowmanager: list the global-menu atoms
  (`_KDE_NET_WM_APPMENU_*`, `_UNITY_*`) in the window manager's own
  `_NET_SUPPORTED`, so Menu does not merge into a list it does not own
  (Q137).
- libs-gui (optional): `-[NSMenuItem setSubmenu:]` should not overwrite an
  item's action and target (Q125); the rewrite does not need it.
- libs-base (optional): hand the process arguments to Foundation on the BSDs
  as on Linux, so the toolkit modules need not (Q200).

## Where this card disagrees with the plan

- MBMenuNode (Phase 2) lists no image, no state images and no
  "shortcut via menu" flag; native pushes carry all three (Q129, Q118,
  Q198), so the model needs them.
- Candidate 4 calls the native protocol revision one "we control on both
  sides". The GNUstep client side is GershwinBehaviors.bundle in
  gershwin-eau-theme, so the revision needs the owner's answer; only the
  toolkit modules are in this repository.
- Candidate 9 should say that the server's receive port moves to the DO
  thread as well. In the old Menu (after ac1f1b9c) the worker runs only
  probes and lookups; the server connection is still served on the main
  run loop in every menu mode (`MenuServeConnectionInMenuModes`), so
  modal panels and tracking still shape when pushes are handled. The
  worker runs requests one after another with a 2 s timeout, so one hung
  program can delay the others by up to 2 s; ARCHITECTURE.md should state
  that bound.
- Phase 2 says D-Bus is handled "through its file descriptor"; it should
  say through libdbus's watch, timeout and dispatch-status callbacks.
  Watching the raw descriptor is what made the old Menu need
  MenuDBusWakeups and its back-off (Q135, Q172, Q173); with the callbacks
  none of that is ported.
- The Phase 2 module table has no row for the toolkit modules, which
  section 7 keeps unchanged. A line "Toolkit modules: reused from
  `Menu/ToolkitModules`, outside the budget" would make that explicit.

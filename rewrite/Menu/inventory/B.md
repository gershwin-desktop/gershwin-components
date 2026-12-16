# Inventory B: protocol importers, DBus, GTK, native protocol, toolkit modules

All paths and line numbers are relative to `Menu/`. Test names refer to `Tests/Unit/` (ObjectTesting sets), `Tests/*.uitest` and `ToolkitModules/tests/`.

## Files read

read: DBusConnection.m (1093 lines)
read: DBusConnection.h (51 lines)
read: DBusMenuImporter.m (1161 lines)
read: DBusMenuImporter.h (56 lines)
read: DBusMenuLayout.m (215 lines)
read: DBusMenuLayout.h (56 lines)
read: DBusMenuActionHandler.m (201 lines)
read: DBusMenuActionHandler.h (39 lines)
read: DBusMenuParser.m (765 lines)
read: DBusMenuParser.h (43 lines)
read: DBusMenuShortcutParser.m (677 lines)
read: DBusMenuShortcutParser.h (42 lines)
read: DBusSubmenuManager.m (364 lines)
read: DBusSubmenuManager.h (45 lines)
read: GTKMenuImporter.m (895 lines)
read: GTKMenuImporter.h (55 lines)
read: GTKMenuParser.m (642 lines)
read: GTKMenuParser.h (59 lines)
read: GTKSubmenuManager.m (320 lines)
read: GTKSubmenuManager.h (48 lines)
read: GTKActionHandler.m (415 lines)
read: GTKActionHandler.h (43 lines)
read: GTKActionTarget.m (54 lines)
read: GTKActionTarget.h (26 lines)
read: GNUStepMenuImporter.m (2335 lines)
read: GNUStepMenuImporter.h (62 lines)
read: GNUStepMenuActionHandler.m (193 lines)
read: GNUStepMenuActionHandler.h (21 lines)
read: GNUStepMenuIPC.h (74 lines)
read: MenuProtocolManager.m (653 lines)
read: MenuProtocolManager.h (136 lines)
read: MenuCacheManager.m (379 lines)
read: MenuCacheManager.h (76 lines)
read: MenuPushGate.m (111 lines)
read: MenuPushGate.h (46 lines)
read: MenuContentsMatch.m (34 lines)
read: MenuContentsMatch.h (13 lines)
read: MenuInfoSubmenu.m (94 lines)
read: MenuInfoSubmenu.h (26 lines)
read: MenuDBusWakeups.m (78 lines)
read: MenuDBusWakeups.h (54 lines)
read: MenuItemSubmenuSwizzle.m (64 lines)
read: ToolkitModules/README.md (84 lines)
read: ToolkitModules/Makefile (99 lines)
read: ToolkitModules/core/gad.h (109 lines)
read: ToolkitModules/core/node.c (135 lines)
read: ToolkitModules/core/mainsync.c (93 lines)
read: ToolkitModules/core/bridge.m (353 lines)
read: ToolkitModules/core/poller.c (305 lines)
read: ToolkitModules/gtk/module.c (733 lines)
read: ToolkitModules/gtk4/gtk4.c (537 lines)
read: ToolkitModules/gtk4/gio-stub.c (63 lines)
read: ToolkitModules/qt/qt.c (580 lines)
read: ToolkitModules/qt/qtplugin.c (67 lines)
read: ToolkitModules/qt/qt-metadata.h (12 lines)
read: ToolkitModules/qt/tools/gen-qt-metadata.py (48 lines)

Tests opened to fill the last column: Tests/Unit/t_DBusMenuLayout.m, t_GTKActionTarget.m, t_MenuContentsMatch.m, t_MenuDBusWakeups.m, t_MenuInfoSubmenu.m, t_MenuProtocolManager.m, t_MenuPushGate.m, t_ShortcutParsing.m, t_ShortcutReregistration.m; Tests/menu_assert.uitest, menu_checkmark.uitest, menu_follows_app.uitest, processes_about.uitest, search_launch_processes.uitest; ToolkitModules/tests/smoke.sh, Unit/t_Gad.m, Unit/t_QtStub.m, mock-menu-server.m, and the test programs gtk2-app.c, gtk3-app.py, gtk3-gmenu-app.py, qt-app.py, qt-plain-app.py (checked for timers only; the scenarios are those smoke.sh asserts on).

Notes on coverage: `MenuCacheManager.*` has no caller outside its own files (grep), so it is listed as one row of dead policy. Not tested at all: every importer class (DBusMenuImporter, GTKMenuImporter, GNUStepMenuImporter, their action handlers and submenu managers) except the parts named below. `t_MenuProtocolManager.m` only tests that a widget is handed to handlers.

## Rows

| Id | Symptom (what a user sees without it) | Trigger (program, toolkit, sequence) | Old code (file:line) | Cause (if known) | Test today |
|----|----------------------------------------|---------------------------------------|----------------------|------------------|------------|
| B01 | A Qt program hangs or its menu stays empty while it unregisters a window and asks for the layout at the same time | Qt/KDE app (dbusmenu): UnregisterWindow call to the registrar arrives while Menu.app waits for a GetLayout reply | DBusConnection.m:16-56 (nested dispatch in 10 ms slices while waiting), :498, :680; timeout 5000 ms | Comment: a reply wait that does not dispatch deadlocks with the app's own call | none |
| B02 | Chromium/Electron apps get no menu: RegisterWindow is lost | Chromium calls RegisterWindow while Menu.app is inside another libdbus dispatch | DBusConnection.m:64-98, :304-318 (real object-path vtable so dispatch does not consume method calls; unknown methods auto-answered UnknownMethod) | Comment: libdbus drops method calls it has no handler for | none |
| B03 | Menu changes announced by an app arrive in the middle of a synchronous call and corrupt state or crash | Any dbusmenu app sending LayoutUpdated during a GetLayout call | DBusConnection.m:100-131 (signal filter forwards with performSelector afterDelay:0), header DBusConnection.h:26-29 | Signals seen mid-sync-call must not run handlers inside libdbus dispatch | none |
| B04 | Clicking a menu item of some dbusmenu apps does nothing | Event call to apps that are strict about argument types | DBusConnection.m:365, :378, :404 (arg 3 forced variant, arg 4 uint32) | Unknown (type strictness of receivers) | none |
| B05 | GTK app menu does not open (Start fails) | GTK Menus.Start called with group ids that were built as signed ints | DBusConnection.m:443-452 (small integer arrays forced unsigned) | Unknown | none |
| B06 | An app that calls an unhandled method waits 25 seconds for the reply | App calls a method Menu.app does not implement on its registrar | DBusConnection.m:1023-1026 (return NO so libdbus answers UnknownMethod instead of leaving the caller to time out) | Comment in code | none |
| B07 | Menu.app starts but no dbusmenu app ever gets a menu: another registrar owns the name | Another global-menu registrar (or old Menu.app) already owns com.canonical.AppMenu.Registrar | DBusConnection.m:253 (REPLACE_EXISTING with ALLOW_REPLACEMENT), :278-280 (failure treated as another registrar owning the name) | By design | none |
| B08 | Menu.app is restarted in a loop on systems without D-Bus | Machine without a session bus | DBusMenuImporter.m:1104-1114 (missing D-Bus is not fatal) | Comment: avoid supervisor restart loops | none |
| B09 | Menu bar freezes for about 15 seconds at startup | Startup scan of all windows over D-Bus | DBusMenuImporter.m:110 (no initial scan, blocking 15 s), :70-72 (registerService deferred until fully initialized), :133, :912-962 (scan only in monitoring mode) | Comment | none |
| B10 | Menu bar freezes or recurses while the importer handles D-Bus data | D-Bus fd becomes readable while a handler already runs on the main thread | DBusMenuImporter.m:1079-1102 (reentrancy guard on processDBusMessages) | Unknown | none |
| B11 | Menu.app spins forever retrying a window whose menu cannot be loaded | App window whose menu fails (not yet exported, crashed) | DBusMenuImporter.m:38, :144, :194, :334, :1010 (failedWindows MenuWindowMemory, 30 s) | Tight-loop guard | none (MenuWindowMemory has t_MenuWindowMemory.m, importer use untested) |
| B12 | A menu shows as "unknown" / does not appear for a window | App registers its window with an unknown or empty service name before it owns it | DBusMenuImporter.m:152-158, :252-266 ("unknown" placeholder upgraded from X11 properties), :764 (sender fallback "unknown"), :162-174 (X11 properties fallback) | Unknown | none |
| B13 | Menu of a window that is still being created is looked up and fails | Transient unmapped window with id 0 | DBusMenuImporter.m:185 (windowId 0 skipped) | Unknown | none |
| B14 | A relaunched app shows the previous instance's menu | App quits and starts again and gets the same X window id | DBusMenuImporter.m:218-238 (cache validated against the current X11 service property), :299-316 (relaunched app re-registered while old load is failing) | X window ids are reused | uitest processes_about.uitest (relaunch, action reaches live instance; GNUstep app, not dbusmenu) |
| B15 | Menu missing for an app that never sends RegisterWindow | App that only sets X11 properties | DBusMenuImporter.m:270-290 (last-resort Registrar GetMenuForWindow) | Unknown | none |
| B16 | Menu stale after the app changes it, or cache shows wrong menu | Any dbusmenu app, LayoutUpdated / ItemsPropertiesUpdated / re-registration | DBusMenuImporter.m:320-326 (cache kept, dropped on those events), :327-340 (failed load unregisters and remembers) | By design | none |
| B17 | Blocking 5 s hang on first menu load | Introspect call on every menu load | DBusMenuImporter.m:369-391 (Introspect only when GDEBUG is set) | Comment: sync call up to 5 s | none |
| B18 | A newly started app has no menu until the user clicks again | App sets X11 properties before it exports the dbusmenu interface, so the first GetLayout fails | DBusMenuImporter.m:414-445, :976-1034 (retryMenuLoad, up to 5 retries, delay 0.2*2^(n-1) s) | Comment: apps set properties before exporting | none |
| B19 | Electron app menus show empty submenus | Electron lazily fills submenus on AboutToShow | DBusMenuImporter.m:470-479 (lazy fill before parse), DBusMenuLayout.m:47-75, :84, :90-92 | Electron answers needsUpdate NO but does fill; root id 0 never a hole; depth cap | Unit t_DBusMenuLayout.m set "DBusMenuLayout" |
| B20 | Menu bar shows nothing when parsing fails | Parse failure of a dbusmenu layout | DBusMenuImporter.m:488-508 (placeholder File/Edit/View menu) | Unknown | none |
| B21 | Menu flickers or reloads many times while an Electron app updates its menu | Electron sends bursts of LayoutUpdated | DBusMenuImporter.m:530-533 (sender versus well-known name match), :543-546 (cancel and re-schedule reloadShownMenu after 0.4 s) | Comment: coalesce bursts | none |
| B22 | Crash when windows are opened and closed quickly (Chrome, Firefox) | Rapid RegisterWindow / UnregisterWindow | DBusMenuImporter.m:608-620 (X11 properties set when path starts with /com/canonical/menu), :628-637 (deferredMenuCheck 0.15 s, cancellable, coalesced) | Comment: crash on quickly opened/closed windows | none |
| B23 | Menu bar keeps showing the menu of a closed window | Window closes while it is the active one | DBusMenuImporter.m:672-697 (unregister dispatches updateForActiveWindow if current) | Unknown | none |
| B24 | Memory growth and stale entries from apps that exited | dbusmenu apps that exit without unregistering | DBusMenuImporter.m:102, :122, :699-725 (30 s cleanup timer) | Unknown | none |
| B25 | Dead code: handleRegisterWindow / handleUnregisterWindow / handleGetMenuForWindow | none (unused) | DBusMenuImporter.m:854-910 | Unknown (appear unused; confirm) | none |
| B26 | Global shortcut of Menu.app's own panel (Force Quit) disappears after a menu refresh | Cached app menu shown again while another handler's items are present | DBusMenuImporter.m:1146-1149, GTKMenuImporter.m:836-841 (reregisterShortcuts only for items whose handler is our own class) | Comment: Force Quit panel lost its shortcut | Unit t_ShortcutReregistration.m (file-level PASS checks, no START_SET) |
| B27 | Menu item of a dbusmenu app activates the wrong item after the app renumbers ids | App renumbers menu ids when menus rebuild | DBusMenuActionHandler.m:92-112 (current id looked up, fallback to remembered tag), DBusMenuLayout.m:155-213 (currentIdForTitlePath, refetch of empty submenus) | Unknown | Unit t_DBusMenuLayout.m (title path resolution expected calls, around lines 195-199) |
| B28 | Menu item stops working after the menu is copied (stub prepended) | Menu copied by prependGNUstepStubIfNeeded | DBusMenuActionHandler.m:15-22 (representedObject dict "dbusInfo" survives deep copy) | Comment | none |
| B29 | Event rejected by apps | Event timestamp | DBusMenuActionHandler.m:150 (timestamp 0), :61 (shortcut only when Ctrl/Alt swap is on) | Unknown | none |
| B30 | Shortcut hints vanish in Chromium incognito, new tab, popups | Chromium omits shortcuts for some windows | DBusMenuParser.m:17-59, :543-554 (per service shortcut cache, cap 32 services) | Chromium behavior | none |
| B31 | Menu.app crashes or garbage values when an app sends a non-number revision or item id | Misbehaving dbusmenu app | DBusMenuParser.m:148-158, :219-226, :416-421 (type guards) | Comment: objc_msgSend_fpret crash | none |
| B32 | Submenu items greyed out although usable; invisible items shown | dbusmenu property quirks | DBusMenuParser.m:497 (invisible skipped), :564-574 (enabled=false ignored for items with submenu), :258 (root title "App Menu") | Unknown | none |
| B33 | Shortcut shows as Control hint with slanted style, or wrong shortcut text | Control shortcuts in GNUstep menus | DBusMenuParser.m:581-598 (Control displayed as Command), GTKMenuParser.m:618-630 (same); tag encoding at DBusMenuParser.m:595-597 is overwritten at :633 (dead) | Comment: GNUstep slants Control shortcuts | Unit t_ShortcutParsing.m sets "gtk accelerator key names" and "global registration policy" (parse side only) |
| B34 | Key hints missing for apps that publish shortcuts under other property names | dbusmenu apps using accel / accelerator / key-binding | DBusMenuParser.m:513-541 | Unknown | none |
| B35 | Key equivalent column too narrow in submenus | Submenu with shortcuts | DBusMenuParser.m:697-701 (update and sizeToFit) | Unknown | none |
| B36 | Many global key grabs / stale grabs after each parse | Every parse of a layout | DBusMenuParser.m:82-91 (batch), :110 (unregisterNonDirectShortcuts per parse) | Unknown | Unit t_ShortcutReregistration.m (partly) |
| B37 | Duplicated legacy parse path that behaves differently | parseLayoutItem legacy | DBusMenuParser.m:195-289 | Unknown (legacy, may be unused) | none |
| B38 | Shortcuts from numeric keysyms, nested arrays or GTK accelerator strings do not work | Apps that send keysyms as numbers, nested arrays, or `<Primary>x` | DBusMenuShortcutParser.m:87-93, :130-197, :223-265 | Unknown | Unit t_ShortcutParsing.m sets "gtk accelerator key names", "key equivalents resolve to X11 keysyms" |
| B39 | Shortcut labels of German (and other) GTK apps are not recognised ("Strg+W") | GTK app in a translated locale showing localized accelerator labels | DBusMenuShortcutParser.m:51-72, :275-279, :323-383 (dgettext gtk40/gtk30/gtk20, context "keyboard label"; setlocale(LC_MESSAGES) because GNUstep does not initialise the C locale) | Comment | Unit t_ShortcutParsing.m set "localized gtk accelerator labels" |
| B40 | Wrong or missing special keys and punctuation / keypad / function keys | Named keys in accelerators | DBusMenuShortcutParser.m:385-490, :492-511 (F1-F35), :584-603 (XStringToKeysym fallback) | Unknown | Unit t_ShortcutParsing.m sets "gtk accelerator key names", "key equivalents resolve to X11 keysyms" |
| B41 | Typing letters/Shift+letter swallowed system-wide by a global grab | App menu with bare or Shift-only shortcuts | DBusMenuShortcutParser.m:522-538 (bare and Shift-only keys not grabbed except F-keys) | Safety rule | Unit t_ShortcutParsing.m set "global registration policy" |
| B42 | Submenu items freeze at old content or the submenu opens empty (dbusmenu) | Opening a dbusmenu submenu | DBusSubmenuManager.m:114-202 (menuWillOpen AboutToShow), :134-140, :184 (refreshedByAboutToShow suppresses duplicate refresh), :182 (refresh if needsRefresh or empty), :191-194 (refresh anyway if AboutToShow failed and the submenu is empty), :222-362 (GetLayout depth 2 with essential properties) | Unknown | none (lazy fill part only via B19) |
| B43 | Crash or dead submenu after the submenu is used (delegate freed) | Submenu delegates | DBusSubmenuManager.m:14-18, :61 (delegate kept as associated object of the submenu), GTKSubmenuManager.m:15-18, :64 | Comment: a global table freed delegates still used by a submenu | none |
| B44 | Quit item disappears after submenu refresh | Moved Quit item (Chromium) | DBusSubmenuManager.m:360-361 (menuWasRefilled keeps the moved Quit) | Unknown | none |
| B45 | Refreshed popup positioned outside the screen | Submenu confinement | DBusSubmenuManager.m:216 (confinement rect = screen frame) | Unknown | none |
| B46 | GTK app relaunch shows old menu / actions go to dead service | GTK app quits and restarts with same window id | GTKMenuImporter.m:90-100, :124-153, :170-189 (relaunch detected by `_GTK_UNIQUE_BUS_NAME` mismatch) | X window ids reused | uitest processes_about.uitest (GNUstep app only) |
| B47 | GTK app has no menu until the next 30 s scan | New GTK window mapped | GTKMenuImporter.m:111-113, :200-214, :340-426 (immediate scan of the specific window when not registered; XGetWindowAttributes validity guard :352-362), :66 (scan at connect) | Comment | none |
| B48 | Menu.app's window list scan fails on some window managers / returns nothing | `_NET_CLIENT_LIST` missing | GTKMenuImporter.m:462-654 (XQueryTree fallback), :593-594 (fix: Status nonzero check) | Bug fix | none |
| B49 | Stale GTK entries and memory growth | GTK apps never unregister | GTKMenuImporter.m:57, :866-893 (30 s cleanup), :887-891 (services shared with other windows keep delegates) | Comment | none |
| B50 | GTK menu actions go to the wrong object path | App path vs window path | GTKMenuImporter.m:293-301 (action path derived by replacing /org/gtk/Menus with /org/gtk/Actions) | Convention | none |
| B51 | GTK menu does not load on first try | App has not exported org.gtk.Menus yet | GTKMenuImporter.m:744-753 (Introspect first), :760-775 (Start([0]) with GetMenus fallback), :792-803 (placeholder "GTK Application") | Unknown | none |
| B52 | GTK menu missing after Menu.app lost its D-Bus connection | Connection dropped | GTKMenuImporter.m:824-830 (reconnect if lost), :324-328 (unregister cleans submenu delegates) | Unknown | none |
| B53 | Menu.app hangs or loops on GTK menu models with cycles or shared groups | Malformed or cyclic org.gtk.Menus | GTKMenuParser.m:94-135, :366-368 (cycle/shared-group guard, depth > 32), :52-59, :384-388 (non-array items skipped) | Unknown | none |
| B54 | GTK items missing or shown twice | GMenuModel dicts, sections, x-canonical-accel | GTKMenuParser.m:155-187 (dict merging), :189-225 (sections flattened with separators), :229-234 (mnemonic underscores stripped), :78-82 (placeholder "GTK App Menu") | Unknown | none |
| B55 | GTK submenu opens empty | Submenu group not in the first Start reply | GTKMenuParser.m:258-355 (sync Start(groupId), then lazy fallback), GTKSubmenuManager.m:19, :72-94, :149-160 (loadedGroups markers; skip when loaded or has items), :168-172, :199-206 (key (group,0) then (group,1)), :252-260 (refreshed items have no shortcuts or submenus, action goes via delegate) | Unknown | none |
| B56 | Legacy GMenuModel code treats invisible items as disabled | Unused legacy parse functions | GTKMenuParser.m:398-566, :520-523 | Unknown (legacy, probably unused) | none |
| B57 | Clicking a GTK item does nothing in an app with the window reopened | Bus name changed since menu was built | GTKActionHandler.m:202-230 (bus name refreshed from the active window's `_GTK_UNIQUE_BUS_NAME`) | Comment | none |
| B58 | Duplicate-titled GTK items activate the wrong action | Activation matched by title | GTKActionHandler.m:17-20, :61-65, :169-187 (title|action maps, matched by title only) | Design limit | none |
| B59 | GTK shortcuts clash with Ctrl on Alt-swapped keyboards | Ctrl to Alt transform of global shortcut | GTKActionHandler.m:77-102 | Unknown | none |
| B60 | Toggle items show wrong check state; extra D-Bus traffic | Stateful actions | GTKActionHandler.m:111-140 (state queried only for names containing toggle/check/radio/_state), :277-283 (toggle by name guess), :309-396 (DescribeAction support memo) | Unknown | none |
| B61 | Unity-style GTK apps (appmenu-gtk-module) items do nothing | unity. actions on the menu path | GTKActionHandler.m:237-265, GTKActionTarget.m:23-45 (unity./app./win. prefixes; /com/canonical/menu/ mapped to /org/appmenu/gtk/window/0), :270 (desktop-startup-id empty) | Unknown | Unit t_GTKActionTarget.m (file-level checks, no START_SET) |
| B62 | gedit window actions do not reach the window | gedit before GTK published the window path | GTKActionTarget.m:9-10, :21, :30-32, :37-38, :44-45 (hard-coded /org/gnome/gedit and /window/N) | Program-specific | Unit t_GTKActionTarget.m (gedit lines) |
| B63 | Qt/GTK app with toolkit module: menu twice, or native handler overridden | Toolkit module present and DBus handler also finds the window | MenuProtocolManager.m:119-132, :137, :213-220 (authoritative GNUstep handler wins), ToolkitModules/core/bridge.m:330-334 (authoritative=YES) | Design | none |
| B64 | Wrong menu after protocol mapping goes stale | Window changes protocol | MenuProtocolManager.m:150-153, :243-248 (stale mapping cleared) | Unknown | none |
| B65 | Bundled GNUstep app menu missing a stub / copied items lose actions | Apps whose menus are copied | MenuProtocolManager.m:176-207 (prependGNUstepStubIfNeeded) | Unknown | none |
| B66 | Window with id 0 or unknown protocol shows no menu | Re-registration for window 0; unknown protocol | MenuProtocolManager.m:299-313 (probe when no mapping), reregister for windowId 0 goes to GNUstep, :465-484 (protocol detection) | Unknown | none |
| B67 | D-Bus fd polled while no dbusmenu handler | DBus processing | MenuProtocolManager.m:501-527, :550 (only via canonical handler) | Unknown | none |
| B68 | Item state (checkmarks, enabled) outdated | State refresh | MenuProtocolManager.m:569-624 (TTL fallbacks), :626-634 (noteMenuBarTracking GNUstep only), :454-460 (unregister -> updateForActiveWindow) | Unknown | uitest menu_checkmark.uitest (checked state of one item) |
| B69 | Server name lost after gdnc restart, apps cannot reach Menu | Distributed notification center restart | GNUStepMenuImporter.m:404-406 (first verification after 5.0 s), :504-547 (verifyMenuServerRegistration, non-repeating 30 s) | Comment: gdnc restart wipes the registry | none |
| B70 | Menu server registration fails at login | Name server not up yet | GNUStepMenuImporter.m:413-502 (retry max 6, delay MIN(30, 2^n) via dispatch_after) | Unknown | none |
| B71 | Menu.app's own DO traffic interferes with its UI connection | Server connection | GNUStepMenuImporter.m:352-358 (dedicated NSConnection, not the default connection) | Unknown | none |
| B72 | Menu bar does not update when an app pushes many changes | Native client pushes | MenuPushGate.m:9-13, :46-60; GNUStepMenuImporter.m:39-57, :72-79 (gate intervals 0.1 s menu / 0.05 s state, deferred push via dispatch_after) | Throttle | Unit t_MenuPushGate.m set "MenuPushGate" |
| B73 | Menu.app slow or stalls on proxy objects | DO proxy menus | GNUStepMenuImporter.m:107-161, :1000-1059 (proxy materialization cache keyed windowId:clientName, "DO NOT REMOVE"), :2135-2165 (state path must not write it) | Comment | none |
| B74 | Menus of crashed GNUstep apps stay in the bar | App dies without unregistering | GNUStepMenuImporter.m:326-334, :551-626 (reconcile every 30 s; kill(pid,0) ESRCH for windowless apps) | Comment | none |
| B75 | A new window gets the menu of an old process that used the same window id | X id reuse across processes | GNUStepMenuImporter.m:652-675 (forget menus of previous owner via _NET_WM_PID), :1224-1231 (late unregister from previous instance ignored) | Comment | uitest processes_about.uitest (relaunch) |
| B76 | Menu of a GNUstep child window not found | App registers child window id | GNUStepMenuImporter.m:721-786 (XQueryTree walk to top-level parent, 1 s miss memo), :707-719 (key type mismatch re-store), :1155-1165 (copies under top-level id follow) | Unknown | none |
| B77 | Menu.app freezes while probing an app | Probe of a hung client | GNUStepMenuImporter.m:788-834, :875-955 (probe on serial queue off the main thread) | Unknown | none |
| B78 | Menu flickers when the same menu is pushed again; Emacs mode menu closes while open | Repeated pushes, Emacs | GNUStepMenuImporter.m:1094-1107 (dedupe only same client and same content), :1125-1137 (keepMenu preserves the displayed menu object), :1167-1177 (client change on the displayed window forces loadMenu); MenuContentsMatch.m:1-34 (tags and representedObject ignored) | Comment | Unit t_MenuContentsMatch.m set "MenuContentsMatch" |
| B79 | Menu bar updates late after focus changes | Coalesced menu check | GNUStepMenuImporter.m:1202-1214, :2320-2333 (deferredMenuCheck 0.15 s); DBusMenuImporter.m:628-637 | Coalescing | uitest menu_follows_app.uitest (bar follows frontmost app) |
| B80 | App-level (windowless) menus missing or doubled | Apps with no window (menu-only apps) | GNUStepMenuImporter.m:1285-1296 (duplicate pid dropped), :1258-1275 (`_MENU_APPLICATIONS` property for Alt-Tab), kill-check in reconcile | Unknown | none |
| B81 | Check marks / enabled states wrong because Menu adds its own items | State update by title | GNUStepMenuImporter.m:1605-1685 (matched by title, Info item recursion at depth 1, depth cap 64), :2222 (menuFromData depth 64) | Comment | none (uitest menu_checkmark.uitest touches a checked item only) |
| B82 | Dynamic menus (open recent, window list) not refreshed | Menus that app rebuilds when opened | GNUStepMenuImporter.m:1729-1849 (refreshDynamicMenusViaProxy; unsupported memo only on NSInvalidArgumentException :1774-1780), :2077-2097 (dynamic menus never counted as fresh) | Unknown | none |
| B83 | Shortcuts of a windowless app stop working when it is not frontmost | Application-level shortcut takeover | GNUStepMenuImporter.m:1868-1920 (first enabled item owns a combination :1891-1910; shortcutViaMenu :1898, :2305-2310) | Unknown | none |
| B84 | Menu open stalls on an unresponsive app | State refresh timeouts | GNUStepMenuImporter.m:1947-1961 (cached connection only, 0.3 s timeouts), :1575-1577 (application state TTL 2.0 s), :2102-2122 (state update throttle 50 ms) | Unknown | none |
| B85 | Apps are not told that menu tracking began | Menu bar tracking notification | GNUStepMenuImporter.m:2004-2071 (port lookup off main, send on main in Default and EventTracking modes, 0.3 s timeout) | Unknown | none |
| B86 | Items of the Info submenu inconsistent: Info/About naming | Info submenu inline | GNUStepMenuImporter.m:26-37; MenuInfoSubmenu.m:16-31, :56-93 ("Info Panel"/"Info"/"About" shown as "About <name>", separators) | Unknown | Unit t_MenuInfoSubmenu.m sets "the label of the info panel item", "Terminal's application menu", "separators", "menus left alone" |
| B87 | Menu action reaches the wrong thread or a dead connection | Action activation of GNUstep items | GNUStepMenuActionHandler.m:12-18, :35-71 (send port cached, not connections, because replies are thread bound), :102-109 (send on main thread), :121-127 (current client resolved from importer) | Comment | uitest processes_about.uitest (About reaches live app) |
| B88 | Click on a menu item right after launch is lost | Client name not yet resolvable | GNUStepMenuActionHandler.m:141-163 (5 lookups with 0.2 s sleep on the main thread) | Unknown | none |
| B89 | Dropped actions leave no trace | Any failing send | GNUStepMenuActionHandler.m:73-100 (every dropped action logged) | Diagnostic | none |
| B90 | Setting submenu on an item removes its action | GNUstep NSMenuItem setSubmenu: overwrites action/target with submenuAction: | MenuItemSubmenuSwizzle.m:12-62 (swizzle restores action and target) | Comment | none directly (t_ClockMenu.m:27 only includes the file) |
| B91 | Menu.app polls D-Bus too often or too long | Socket wakeups | MenuDBusWakeups.m:8-13, :16, :38-67 (rearm 0.1 s, longest quiet 2.0 s, poll 2.0 s, backoff after 3 empty wakeups); user in MenuController.m:247-320 (group A) | Policy | Unit t_MenuDBusWakeups.m set "MenuDBusWakeups" |
| B92 | Cached menu manager caching switched off | MenuCacheManager | MenuCacheManager.m:78-99, :114-118, :127-129 (maxSize 0, maxAge 0), :46-57, :337-377 (complex app list incl. GIMP, 4x age) | Unused: no caller outside its files | none |
| B93 | Toolkit module off in Menu-less sessions / non X11 | GTK/Qt/GTK4 module loaded in a program without X11 | ToolkitModules/gtk/module.c:97-148 (symbols found by dlsym; any missing disables; no X11 xid function disables), gtk4/gtk4.c:420-, qt/qt.c qt_start (Qt version, WidgetS, GLib loop checks) | Design: no toolkit headers | smoke.sh (positive path only) |
| B94 | Menu appears twice: toolkit's own in-window bar plus global bar | GTK/Qt/GTK4 app with module | ToolkitModules/core/poller.c:45-60 (in-window bar hidden only while Menu.app shows it); gtk/module.c:426-441, :476-480 (show_cb re-hides bar the app shows again); qt/qt.c bar_is_shown/set_bar_shown; gtk4/gtk4.c:395 | Design | smoke.sh checks "MENUBAR VISIBLE False" for gtk3, qt |
| B95 | Qt app hangs on startup waiting for D-Bus global menu | Qt with a registrar on the bus | ToolkitModules/qt/qt.c (setAttribute AA_DontUseNativeMenuBar before start) | Comment: Qt otherwise hands its bar to the D-Bus global menu and stalls when that does not answer | smoke.sh qt5/qt6 (if PyQt installed) |
| B96 | Module changes not noticed / extra work | Module watches menus every 500 ms by signature | core/poller.c:112-128, :145-153 (tick compares signature), TICK_MS 500 in gtk4/gtk4.c:21, qt/qt.c:19 | Design | Unit t_Gad.m set "signature" |
| B97 | Main thread of the app blocked by Menu.app queries | Snapshot over thread | core/mainsync.c:56-93 (gad_main_call waits at most 250 ms; late result destroyed), poller.c SNAPSHOT_TIMEOUT_MS 250 (:16) | Design | none |
| B98 | Possible crash (unclear): stack request used after timeout | Main call timed out, abandoned idle runs later | core/poller.c ~:277-285 and gtk/module.c run_on_main pass a stack-allocated SnapshotRequest to gad_main_call; after the 250 ms timeout the abandoned main_call_idle may still call fn(arg) on a dead stack frame | Suspected latent bug, unconfirmed | none |
| B99 | Single window menu answered for any window id | Menu names the application's window, not the toplevel | core/poller.c:76-87, gtk/module.c:482-496 (entry_for_xid single-live-entry fallback) | Comment | none |
| B100 | Menu entries for closed windows linger | Windows disappear | core/poller.c:89-96, :135-143 (drop gone windows); gtk/module.c:469-474 (destroy_cb unregisters, entries marked dead not freed :505-506) | Unknown | none |
| B101 | App menu bridge lost after notification daemon restart | gdnc restart | core/bridge.m:99-118 (re-resolve client name check), :14, :173-190 (2.0 s maintenance timer), :192-204 (push failure marks disconnected) | Comment | none |
| B102 | Calls from the app to Menu.app hang the app | Menu.app unresponsive | core/bridge.m:15, :130-132 (0.5 s call timeout) | Design | none |
| B103 | Shortcuts in toolkit apps handled twice or lost | Items with key | core/bridge.m:54-57 (shortcutViaMenu for any item with a key); node.c:37-53 (accel only printable Latin-1), :47-49 (Control to Command) | Design | Unit t_Gad.m sets "accelerators", "menu data for Menu.app" |
| B104 | Shortcuts of translated GTK/Qt menus missing | Accelerator text in other languages | core/node.c:63-108 (label parser with translated modifier names); gtk/module.c accel resolution order (accel path, closures, GtkAccelLabel, parse label text; GIMP draws its shortcut as own label; dgettext gtk30/gtk20) | Comment (GIMP) | Unit t_Gad.m set "accelerator text" |
| B105 | BSD: module crashes in programs started without GNUstep init | BSD process loading module | core/bridge.m:282-292 (GSInitializeProcess on BSD) | Unknown | none |
| B106 | Menu.app update requests from the app produce errors | requestApplicationMenuUpdate / menuBarDidBeginTracking | core/bridge.m:267-275 (no-ops) | Design | none |
| B107 | GTK property changes (hover) flood Menu.app with pushes | notify::* on menu items while pointer moves | gtk/module.c:163-176 (only sensitive/visible/active/inconsistent/label/submenu/use-underline/accel-path relevant), :447-455, :474 (FLUSH_DELAY_MS 100 debounce) | Comment: hover flips focus props | none |
| B108 | Menu items that GTK fills only when used are empty (Recent files, etc.) | GTK 2/3 apps with lazily filled submenus | gtk/module.c:296-381 (emit show, select+deselect, activate in that order; mode remembered via "gad-fill-mode", "gad-probed"; refreshed on tracking BUILD_REFRESH) | Comment | smoke.sh (gtk3 "Recent 1", "REFRESH") |
| B109 | Menu bar not found for GTK windows that never signal | Menu bars created before module loaded | gtk/module.c:498-535 (registered on first "map" via emission hook; xid 0 skipped :505-509) | Unknown | smoke.sh gtk3, gtk2 |
| B110 | Tear-off items appear in menus; deep menus loop | GTK 2 | gtk/module.c:399-400, :706 (tearoffs skipped), :388 MAX_DEPTH 16 | Unknown | smoke.sh gtk2 |
| B111 | Menu not re-pushed after Menu.app restart | Menu.app restarted, module already running | gtk/module.c:545-555, :732 (2000 ms tick re-pushes when connection state changes), :611-615 | Design | none |
| B112 | Activation of a disabled or submenu item runs something | Activation from Menu.app | gtk/module.c:560-583 (plain tree rebuilt, only enabled non-submenu leaf, via main idle) | Safety | smoke.sh "ACTIVATED Open" |
| B113 | GTK 4 menu actions not reflected: win. actions' state unknown | GTK 4 apps with win. actions | gtk4/gtk4.c:96-146, :335-345 (state read from model buttons because win. scope groups are not queryable), :238-262 (app. actions queried via GApplication), :264-271 (hidden-when action-missing/action-disabled), :228 (items without label dropped), :300 (no action and no submenu: disabled), :285-298 (accel attribute, else gtk_application_get_accels_for_action) | Comment | none (smoke.sh has no GTK 4 case) |
| B114 | Every GLib program loads Objective-C runtime | GIO module loaded by all GLib programs | gtk4/gio-stub.c:23-60 (stub only loads core when gtk_get_major_version() == 4; handle never closed because GIO unloads the module) | Comment | none |
| B115 | Qt plugin not found / wrong plugin used | Qt 6 loads only plugin matching its minor version; programs with libs exporting qt_plugin_instance | ToolkitModules/Makefile:QT6_MINORS (6.2 to 6.40 stubs), qt/qtplugin.c:19-27, :30-67 (anchor symbol instead of qt_plugin_instance, e.g. qterminal's libqtermwidget6), qt-metadata.h, Makefile `-Wl,--build-id=none` | Comment | Unit t_QtStub.m set "Qt plugin stub" |
| B116 | Qt module misreads memory on an unknown Qt version | Qt 5.15, 6.x private layout assumptions | qt/qt.c:211-232 (qstring_layout_ok), :~330-345 (first window proves vtable layout, else switched off), qt_start version check | Comment | none |
| B117 | Qt menus filled only when shown stay empty or stale | Qt apps using aboutToShow | qt/qt.c:250-290 (probe empty menus with aboutToShow, remembered in gProbed/gFilled up to 256, refresh when dynamic) | Comment | smoke.sh qt ("Recent 1", "Recent 2") |
| B118 | Qt menu bar inside plain widget (not QMainWindow) missing | Non-QMainWindow windows | qt/qt.c find_menu_bar_below (qt_qFindChildren_helper) | Comment | smoke.sh qtplain |
| B119 | Qt "&" mnemonic and shortcut hints in titles | QAction text | qt/qt.c qstring_to_utf8 (as_menu_text: "&&" literal, "&" dropped, text after TAB dropped) | Unknown | none |
| B120 | Qt libraries loaded privately (language bindings) not found | PyQt style programs | qt/qt.c sym() (looks up libQt6/libQt5 by name with RTLD_NOLOAD) | Comment | smoke.sh qt (PyQt) |

## Timers

| file:line | period | why it exists |
|-----------|--------|---------------|
| DBusConnection.m:128 | 0 s (next run loop pass) | deliver D-Bus signals outside libdbus dispatch |
| DBusConnection.m:35-39, :680 | 10 ms slices up to 5000 ms | poll loop while waiting for a call reply with nested dispatch (not a timer object) |
| DBusMenuImporter.m:102, :122 | 30 s repeating | cleanupStaleEntries for exited apps |
| DBusMenuImporter.m:432 | 0.2 * 2^(n-1) s one-shot (0.2/0.4/0.8/1.6/3.2), up to 5 | retry GetLayout |
| DBusMenuImporter.m:546 | 0.4 s | coalesce LayoutUpdated bursts (reloadShownMenu) |
| DBusMenuImporter.m:637 | 0.15 s | deferredMenuCheck, coalesces RegisterWindow spam |
| DBusMenuImporter.m:144, :194 | 30 s memory | failedWindows memory (MenuWindowMemory), not a timer |
| GTKMenuImporter.m:57 | 30 s repeating | cleanupStaleEntries (GTK apps never unregister) |
| GNUStepMenuImporter.m:73 | gate delay (interval - elapsed + 0.01) | deferred push through MenuPushGate (dispatch_after) |
| GNUStepMenuImporter.m:330 | 30 s repeating | reconcileMenusWithLiveWindows (crashed apps) |
| GNUStepMenuImporter.m:406 | 5.0 s once | first MenuServer registration check |
| GNUStepMenuImporter.m:422 | MIN(30, 2^attempt) s, max 6 | registration retry (dispatch_after) |
| GNUStepMenuImporter.m:542 | 30 s non-repeating, rescheduled | verifyMenuServerRegistration |
| GNUStepMenuImporter.m:1209 | 0.15 s one-shot | deferredMenuCheck |
| GNUStepMenuImporter.m:741, :784 | 1.0 s memo | child window to parent miss memo (not a timer) |
| GNUStepMenuImporter.m:1575-1577 | 2.0 s TTL | application state refresh TTL (not a timer) |
| GNUStepMenuImporter.m:1960-1961, :2059-2060 | 0.3 s | request/reply timeouts (not timers) |
| GNUStepMenuImporter.m:2102-2122 | 50 ms | state update throttle (MenuPushGate interval) |
| GNUStepMenuActionHandler.m:158 | 0.2 s sleep, up to 4 times | wait for client name lookup, on the main thread |
| MenuController.m:320 (group A file) | 2.0 s (MenuDBusPollInterval) | D-Bus poll timer whose policy is MenuDBusWakeups.m:8-67 |
| ToolkitModules/core/bridge.m:186 | 2.0 s repeating | connection maintenance |
| ToolkitModules/core/bridge.m:15, :130-132 | 0.5 s | call timeout |
| ToolkitModules/core/poller.c:161 | 500 ms (TICK_MS in gtk4/gtk4.c:21, qt/qt.c:19) | poll windows and menu signatures |
| ToolkitModules/core/mainsync.c:56-93 | 250 ms (SNAPSHOT_TIMEOUT_MS) | wait for main-thread snapshot |
| ToolkitModules/gtk/module.c:474 | 100 ms | debounce (FLUSH_DELAY_MS) of menu pushes |
| ToolkitModules/gtk/module.c:732 | 2000 ms | re-push when Menu.app connection state changes |

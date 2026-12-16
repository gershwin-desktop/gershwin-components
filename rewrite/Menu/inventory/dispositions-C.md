# Dispositions C: sections 8 to 11 of QUIRKS.md

Card R1.1-C. One line per QUIRKS row of section 8 (menu tracking, keyboard
and shortcuts), 9 (Quit, Force Quit and menuless programs), 10 (Search) and
11 (media keys and media control), in QUIRKS order. Code read as of the
`rewrite` branch (symbols, not line numbers). "Candidate n" is the numbered
list of PLAN.md, Phase 1. Tests marked "new" are to be written; the others
exist in `Menu/Tests/Unit` or `rewrite/Menu/Tests/AB/scenarios` and are
ported or run against both binaries.

Design terms used below: "grab diff" means the Shortcuts module computes
the set of key grabs as a function of the shown (normalized) model plus the
persistent desktop and hardware keys, and sends only the difference to the
X server; "token" is the opaque activation token of `MBMenuNode`.

| Id | Disposition | Module | Test in the rewrite |
|----|-------------|--------|---------------------|
| Q218 | `model:` the bar is one opaque view that draws its titles and opens dropdowns itself (candidate 8); no `NSMenuView` subclass, so no mouseUp forwarding loop between widget and view exists. | Bar UI | t_BarView (new) "mouse up on a title" |
| Q219 | `model:` dropdowns are built from immutable `MBMenuNode` values when they open; a model that arrives during tracking is held by Bar state and applied when tracking ends, so no tracked `NSMenu` is ever changed. | Bar state | t_MenuBarStateMachine "the end of a menu's tracking" (port); gs-change-menu.sh |
| Q220 | `once:` libs-gui never orders out a first-level dropdown under the default interface style; the Bar UI orders out the dropdown it opened when tracking ends. A libs-gui fix is listed below for the owner. | Bar UI | bar-menu-close.sh (new, A/B: click, release, bar clickable again) |
| Q221 | `model:` same rule as Q219: Bar state never replaces the shown menu while a dropdown is open, and the Bar UI closes only the panel it owns by reference, never messaging a freed menu. | Bar state | gs-change-menu.sh with a menu held open (new variant) |
| Q222 | `once:` item states of a native program are computed by the program only when asked (validation); the Native source asks once per press on the DO thread with one timeout, no 2 s TTL. Client side in gershwin-eau-theme. | Native source | gs-checkmark.sh (new: state toggled, shown on first open) |
| Q223 | `model:` grab diff: when the shown model changes, the previous program's grabs leave the set; no pid and window id switch rule in the shortcut code. | Shortcuts | t_ShortcutGrabs (new) "switching programs"; heavy/chrome_shortcuts.uitest |
| Q224 | `model:` grab diff: switching back shows that program's model again and its grabs return in the same diff; nothing has to re-register. | Shortcuts | t_ShortcutGrabs (new) "switching back"; dbusmenu-shortcuts.sh (new) |
| Q225 | `model:` the Model module's menu diff compares values (titles, keys, state, structure), ignoring source ids; activation goes by token, so changed ids alone change nothing on screen. | Model | t_MenuDiff (new, from t_MenuContentsMatch) |
| Q226 | `model:` every item activates through its token back to its source; there are no targets, so no item can be left without one. | Model | t_MBMenuNode (new) "activation token"; menu_assert.uitest |
| Q227 | `once:` the 0.15 s title highlight after a shortcut chose an item, shown only for the program on the bar with no menu open; a listed timer. | Bar UI | t_BarView (new) "shortcut feedback" |
| Q228 | `once:` a desktop shortcut of Menu (search, Force Quit) refused by the server is reported once; the refusal comes from the batched grab of Q250. | Shortcuts | t_ShortcutGrabs (new) "a refused desktop key" |
| Q229 | `once:` Menu skips the toolkit's `finishLaunching` and installs the key and main window observers itself, since without them the backend drops every key for Menu's panels. | System | t_MenuApplicationKeys (new, GUI) |
| Q230 | `model:` grabs come from the normalized model's nodes, whatever source or handler made them; Menu's own items are nodes like any other, so no handler-class filter exists. | Shortcuts | t_ShortcutGrabs (new) "Menu's own items"; t_ShortcutReregistration (port the item walk) |
| Q231 | `once:` Chromium leaves shortcuts out of some windows' layouts; the DBusMenu source keeps the last shortcuts per service and item and fills them in. | DBusMenu source | t_DBusMenuLayout "missing shortcuts" (new set) |
| Q232 | `policy:` Control shortcuts of foreign programs are shown as Command, one rule of `normalizeMenu`; the parser's dead tag encoding is dropped (see Q245). | Model | t_NormalizeMenu (new) "Control shown as Command"; t_ShortcutParsing |
| Q233 | `once:` some DBusMenu programs publish shortcuts as `accel`, `accelerator` or `key-binding`; the DBusMenu source reads those names besides `shortcut`. | DBusMenu source | t_ShortcutParsing "property names" (new set) |
| Q234 | `model:` grab diff replaces the unregister and grab on every parse: a parse that changes no shortcut sends no X request. | Shortcuts | t_ShortcutGrabs (new) "a new layout with the same keys" |
| Q235 | `once:` foreign programs send keys as numbers, nested arrays or GTK accelerator strings; one parser in the DBusMenu source turns them into key and modifiers. | DBusMenu source | t_ShortcutParsing (port) |
| Q236 | `once:` translated GTK accelerator labels are turned back with GTK's message catalogs (keyboard label context), in the same parser. | DBusMenu source | t_ShortcutParsing "localized gtk accelerator labels" (port) |
| Q237 | `once:` named keys, function keys F1-F35 and the keysym fallback, in the same parser; function keys are the one modifier-less grab. | DBusMenu source | t_ShortcutParsing "gtk accelerator key names" (port) |
| Q238 | `once:` bare and Shift-only keys are never grabbed (they belong to text fields), except function keys: one rule of the grab set. | Shortcuts | t_ShortcutParsing "global registration policy" (port) |
| Q239 | `model:` the walk runs over immutable model values, never over a live `NSMenu` item array. | Shortcuts | - (structural; t_ShortcutGrabs covers the walk) |
| Q240 | `once:` libs-back drops key presses for a program without a key window, so open-menu keys are read from a keyboard grab on the X thread's connection, released before the chosen action runs. | Shortcuts | t_MenuTrackingKeyboard (port); menu-keyboard.sh (new) |
| Q241 | `once:` the theme leaves its tracking loop running after Return; the Bar UI ends tracking with a button release. Kept until the theme is fixed (listed below); must also work under the GNUstep theme. | Bar UI | menu-keyboard.sh (new: Return runs Select All at once, both themes) |
| Q242 | `once:` a program's own Control/Command chord stays with it; Menu grabs Alt plus the key instead, one rule of the grab set. | Shortcuts | t_ShortcutParsing "global registration policy"; t_ShortcutGrabs (new) |
| Q243 | `once:` Alt is the Command key, a fixed rule of the grab set; `GershwinSwapCtrlAlt` is only read, never written at first run (nothing in the desktop sets it). | Shortcuts | t_ShortcutGrabs (new) "modifier mapping" |
| Q244 | `model:` a shortcut is keyed by its node's token, not by an item address or a service, path and title string; a model shown again carries the same tokens. | Shortcuts | t_ShortcutGrabs (new) "a menu shown again" |
| Q245 | `drop:` the modifier bits packed into the tag are overwritten later in `DBusMenuParser` (dead); the token carries the DBusMenu item id. | - | - |
| Q246 | `model:` the grab set has three parts (program model, desktop shortcuts, hardware keys); a program switch changes only the first. | Shortcuts | t_ShortcutGrabs (new) "persistent keys" |
| Q247 | `model:` grab diff: a key the next menu grabs again is never ungrabbed, so the deferred ungrab and its flush are not needed. | Shortcuts | t_ShortcutGrabs (new) "shared keys across a switch" |
| Q248 | `model:` there is no probe grab; refusals come from the batch (Q250), so no flush before a probe. | - | - |
| Q249 | `model:` ungrabs and grabs of one diff go out in order on one connection, so the server has processed the ungrab before the grab; no second try. | Shortcuts | t_ShortcutGrabs (new) "fast switch" (stub server) |
| Q250 | `once:` grabs go out as one batch; refusals (BadAccess) are matched by request serial and half-grabbed lock combinations released: an X protocol rule. | Shortcuts | t_ShortcutGrabs (new) "refusals by serial" |
| Q251 | `once:` each grab is made under every NumLock, CapsLock and ScrollLock combination, masks from the modifier map, lock bits ignored when matching: an X rule. | Shortcuts | t_ShortcutGrabs (new) "lock combinations" |
| Q252 | `policy:` Command-Space is reserved for search; `normalizeMenu` drops it from any program's item, and the grab set always holds it. | Model | t_NormalizeMenu (new) "reserved desktop keys"; search-open.sh (new) |
| Q253 | `drop:` covered by Q250 (a key another program holds is a refusal and simply left out). | - | - |
| Q254 | `once:` a grabbed key never reaches the focused window, so all program grabs are suspended while the search field has the keyboard and the diff is applied on resume. | Shortcuts | t_ShortcutGrabs (new) "suspend and resume" |
| Q255 | `once:` hardware keys are registered by keysym, grabbed with AnyModifier and dispatched by keysym, since some have no dedicated keycode. | Shortcuts | t_ShortcutGrabs (new) "hardware keys by keysym" |
| Q256 | `once:` the power key listens for the release too, to tell a short from a long press. | Shortcuts | t_MenuPowerKey (port) |
| Q257 | `model:` one X thread owns the connection and nothing else syncs on it, so no event can wait unseen in Xlib's queue (candidate 3). | Focus | t_XThread (new) "queued events are read" |
| Q258 | `model:` the X thread's loop has a pool per event and logs key presses only when debugging, as its standard shape. | Focus | - (structural) |
| Q259 | `model:` the X thread handles X errors in a trap and runs for the life of Menu; no exception pause loop. | Focus | t_MenuXErrorTrap (port) |
| Q260 | `model:` the X thread is never stopped and joined during a menu rebuild; it lives as long as Menu. | - | - |
| Q261 | `once:` items with Command (Super) also get an Alt grab, one rule of the grab set. | Shortcuts | t_ShortcutGrabs (new) "Super items" |
| Q262 | `drop:` covered by Q238 (one rule: no grab without a modifier, function keys aside). | - | - |
| Q263 | `model:` the added Quit is part of the normalized model, so a new reading of the program's menus keeps it and its grab. | Shortcuts | t_ShortcutGrabs (new); dbusmenu-no-quit.sh |
| Q264 | `drop:` the rewrite has one X connection; without a display Menu cannot show a bar and exits with a message at start. | - | - |
| Q265 | `once:` the shortcut parser accepts `cmd` as the Command modifier, as the GlobalShortcuts pane writes it. | Shortcuts | t_ShortcutParsing "cmd modifier" (new case) |
| Q266 | `policy:` a menu without Quit gets the application menu named after the program with Quit and Command-Q; GNUstep programs excluded (Q274). Candidate 7. | Model | t_NormalizeMenu (new) "missing Quit"; dbusmenu-no-quit.sh; nomenu-default.sh |
| Q267 | `drop:` `closeActiveWindow:` and `sendAltF4ToWindow:` have no caller in Menu (dead); answers open question A52. Closing windows is Q281's WM_DELETE_WINDOW. | - | - |
| Q268 | `policy:` `normalizeMenu` runs on every model value a source delivers, so a refilled GIMP menu gets its Quit moved again with no refill hook. | Model | t_NormalizeMenu (new) "a refilled File menu"; gs-file-first.sh |
| Q269 | `policy:` Quit is recognized by label in many languages, mnemonics, action id and Cmd/Ctrl-Q: a rule of `normalizeMenu`, ported from `MenuQuitItemIsQuit`. | Model | t_MenuQuitPolicy "labels", "menus" (port) |
| Q270 | `policy:` the label rule keeps Exit Full Screen, Close Window and Force Quit... apart from Quit. | Model | t_MenuQuitPolicy "labels" (port) |
| Q271 | `policy:` Quit is searched to depth 8 in the program's nodes; Menu's own nodes are skipped by role, not by title glyph or marker. | Model | t_MenuQuitPolicy "menus" (port, roles instead of markers) |
| Q272 | `policy:` terminals and Emacs keep Command-Q: the added Quit gets no key for them. | Model | t_MenuQuitPolicy "programs" (port) |
| Q273 | `policy:` terminals still get the added menu; its Quit takes the key only when the program has no menus of its own (xterm). | Model | t_MenuQuitPolicy "Command-Q of the added Quit" (port) |
| Q274 | `policy:` GNUstep programs get no added Quit or application menu: a menu without Quit is theirs on purpose (`MenuQuitPolicy.h`, Workspace); Quit in File still moves (S05). | Model | t_MenuQuitPolicy "programs"; gs-no-quit.sh; gs-file-first.sh |
| Q275 | `policy:` no application menu for a window nothing names (the App names module returns no name). | Model | t_MenuQuitPolicy "programs nothing installed names" (port) |
| Q276 | `once:` reverse-domain classes become display names (last part, capitalized), in App names only. | App names | t_MenuQuitPolicy "programs" name cases (moved to t_AppNames, new) |
| Q277 | `once:` a Wine window is named after its executable without `.exe`, in App names. | App names | t_AppNames (new, from t_MenuQuitPolicy) |
| Q278 | `once:` the program's name as the Dock gives it (bundle, desktop entry short name, tidied class), port of the tested code, one cache per directory signature. | App names | t_MenuDesktopEntryNames (port); nomenu-desktop-entry.sh; nomenu-entry-removed.sh |
| Q279 | `once:` without bundle or entry: class, instance, executable, title part; generic names (Java classes, interpreters) skipped. | App names | t_MenuQuitPolicy "programs nothing installed names" (port); nomenu-generic-class.sh |
| Q280 | `once:` the executable is read only for a window of this computer (WM_CLIENT_MACHINE), since a remote pid names nothing here. | App names | t_AppNames (new) "a remote window" |
| Q281 | `once:` the added Quit sends WM_DELETE_WINDOW to the program's deletable non-transient windows (same pid and machine, else class), never kills: an ICCCM rule. | Quit and Force Quit | t_MenuQuitPolicy "windows" (port); nomenu-quit.sh (new) |
| Q282 | `model:` the Quit item's token names the program its model was made for, so a late key press can only close that program's windows. | Quit and Force Quit | t_QuitAction (new) "token names the program" |
| Q283 | `model:` the basic application menu with Quit and Command-Q is shown at once while menus are awaited (slice S2), so no separate arming state. | Bar state | t_MenuBarStateMachine "a window whose menus are awaited" (port); dbusmenu-late-export-600.sh |
| Q284 | `model:` the Quit action uses the window in its token, never a fresh `_NET_ACTIVE_WINDOW` read, so a 0 during focus moves does not matter. | Quit and Force Quit | t_QuitAction (new) "no active window" |
| Q285 | `policy:` a Quit in a first File menu (GIMP) moves into an added application menu as "Quit <Name>" with its action, key and separator. Candidate 7. | Model | t_MenuQuitPolicy "a Quit in the File menu" (port); gs-file-first.sh |
| Q286 | `model:` `normalizeMenu` returns a new value and never mutates the source's model, so there is nothing to put back when the bar moves on. | Model | t_NormalizeMenu (new) "input unchanged" |
| Q287 | `model:` the four arming states disappear: the Quit is a node of the shown model and its grab follows the grab diff. | - | - |
| Q288 | `model:` grab diff: the added Quit's key is grabbed only while its model is shown. | Shortcuts | t_ShortcutGrabs (new) "added Quit follows the bar" |
| Q289 | `once:` the Force Quit panel floats above other windows, one-shot, so a hung program cannot cover it. | Quit and Force Quit | force-quit.sh (new) |
| Q290 | `model:` the window part of the list follows client list changes pushed by the Focus module's X thread instead of a 1 s timer; selection kept by pid. | Quit and Force Quit | t_ForceQuitList (new) "rows follow programs, selection by pid" |
| Q291 | `once:` hogs without windows are sampled off the main thread only while the panel is open (0.7 s, then 2 s): CPU use needs two readings. Listed timer. | Quit and Force Quit | t_ProcessHogMonitor (port) |
| Q292 | `once:` only the user's own processes, never pid 1 or zombies; Menu itself listed. | Quit and Force Quit | t_ProcessHogMonitor (port) |
| Q293 | `once:` a reused pid has no CPU history (start token compared); the first reading judges memory only. | Quit and Force Quit | t_ProcessHogMonitor (port) |
| Q294 | `once:` programs with windows come from `_NET_CLIENT_LIST` and `_NET_WM_PID` (Focus facts), never from the Workspace, which may be the hung program. | Quit and Force Quit | t_ForceQuitList (new) "no Workspace call" |
| Q295 | `once:` icons only for windowed programs from an existing bundle, a generic one otherwise; the lookup cached including misses. | Quit and Force Quit | t_ForceQuitList (new) "icons" |
| Q296 | `once:` a killed hog leaves the list at once. | Quit and Force Quit | t_ForceQuitList (new) |
| Q297 | `once:` ESRCH from kill is not an error (the process ended meanwhile). | Quit and Force Quit | t_ForceQuitList (new) "already gone" |
| Q298 | `once:` Force Quit sends SIGKILL after a caution alert about unsaved work. | Quit and Force Quit | force-quit.sh (new) |
| Q299 | `once:` the Force Quit button grows to its translated title and follows the selection. | Quit and Force Quit | t_ForceQuitPanel (new, GUI) "long title" |
| Q300 | `once:` the panel is built on first use; registering its shortcut needs no panel. | Quit and Force Quit | start-time number in Tests/Perf (R0.7) |
| Q301 | `once:` Force Quit... in the Command menu and Command-Shift-Escape: the feature itself. | Quit and Force Quit | force-quit.sh (new) |
| Q302 | `model:` search reads the current program model from Bar state, which is a value independent of what the bar view shows. | Search | t_SearchIndex (new) "model while the bar is cleared" |
| Q303 | `once:` a user `NSMenuInterfaceStyle` other than the theme's stops libs-gui from showing top-level menus; Menu warns at launch. | System | t_MenuStyleWarning (new) |
| Q304 | `once:` Menu is never the active program, so keys go to the search box and a click outside closes it, routed by hand in the application class. | Search | t_ActionSearchFocus (port) |
| Q305 | `once:` closing the box returns the keyboard to the window that was frontmost with a pager-style activation, unless the user moved on; X leaves it at the root otherwise. Window manager alternative listed below. | Search | t_MenuFocusReturn (port); search-close-focus.sh (new) |
| Q306 | `once:` a result that brings a program forward leaves the keyboard to that program (no focus return). | Search | t_MenuFocusReturn "search results that bring a program forward" (port) |
| Q307 | `once:` the box ignores focus loss for 50 ms after opening (hidden, settling, open phases); a listed timer. | Search | t_ActionSearchFocus (port) |
| Q308 | `model:` the X thread reports the box's MapNotify; the field is focused then, replacing the three timed retries; visible means mapped. | Search | search-open.sh (new: opened from another program) |
| Q309 | `once:` the field is not selected again once editing has begun, so first letters typed are kept. | Search | search-open.sh (new: type at once) |
| Q310 | `once:` the box is a borderless window typed as a dock window before its first map, so the window manager stacks it above its results and not as a dialog. | Search | search-open.sh (new, stacking check) |
| Q311 | `once:` the borderless box can become key without becoming main or active. | Search | t_ActionSearchFocus (port) |
| Q312 | `once:` the box catches Escape before the theme's field editor swallows it. | Search | search-keys.sh (new) |
| Q313 | `once:` Up and Down move through the results via the field delegate's command handling; no method exchange on every NSTextView. | Search | search-keys.sh (new) |
| Q314 | `once:` Return runs the highlighted or first enabled result; a field action that only ends editing is ignored. | Search | search-keys.sh (new) |
| Q315 | `once:` the field is read again when the debounce fires, since the popup can swallow the last key's callback. | Search | t_SearchQuery (new) |
| Q316 | `once:` box and results close together; no empty results window stays mapped. | Search | search-keys.sh (new: no match) |
| Q317 | `once:` results close on focus loss, except while the result list holds the key window; Menu's own windows do not count. | Search | t_ActionSearchFocus (port) |
| Q318 | `drop:` covered by Q254 (grabs suspended while the field has the keyboard). | - | - |
| Q319 | `model:` the box is placed by the pure bar geometry (real bottom edge, primary monitor), candidate 11. | Search | t_MenuBarGeometry "search box" (new set) |
| Q320 | `once:` on a scale change the box and results menu are made again, because the backend measures a window only when its frame changes. | Search | t_SearchScale (new, GUI) |
| Q321 | `once:` the theme's search field when it has one, else a rounded field on a solid backdrop. | Search | search-open.sh under both themes (new) |
| Q322 | `model:` Menu's own Search item is left out by its node role, not by title or action. | Search | t_SearchIndex (new) "own items" |
| Q323 | `model:` the Applications list is a model value built at start and on change, not a lazily filled submenu, so search sees it at once. | Search | t_SearchIndex (new) "applications"; search_launch_processes.uitest |
| Q324 | `once:` ranking (title prefix, word start, title contains, path), 15 results, menu order within a rank, rows capped to fit. | Search | t_SearchRanking (new) |
| Q325 | `once:` fewer than 3 menu matches add Run, Go To and file results. | Search | t_SearchRanking (new) |
| Q326 | `once:` Run results from bundles (30 s cache) then PATH; Go To for path-like queries, non-folders disabled. | Search | t_SearchRanking (new) "run and go to" |
| Q327 | `once:` file search from 2 characters, after 0.15 s without a key, older searches cancelled. Listed timer. | Search | t_SearchQuery (new) |
| Q328 | `once:` `mdfind` runs off the main thread only if present, query quoted, at most 15 paths. | Search | t_SearchQuery (new) "no mdfind" |
| Q329 | `once:` result groups and top-level menus separated. | Search | t_SearchRanking (new) |
| Q330 | `once:` the results list is anchored at the box's origin, as wide as the box, trimmed to its rows, highlighted after placing. | Search | search-keys.sh (new, pixels) |
| Q331 | `model:` the search phases are explicit state; a popup asked for in the hidden phase is not shown. | Search | t_ActionSearchFocus (port, new case) |
| Q332 | `once:` launching never blocks the box: `launchApplication:` waits on the Workspace over DO, so launches run detached, never on the shared DO thread. | Search | search_launch_processes.uitest |
| Q333 | `model:` results activate through tokens to their source, which handles a failed call; no foreign target runs inside Menu. | Search | t_SearchIndex (new) "a failing action" |
| Q334 | `model:` Search owns its results list and closes it by reference; no sweep over windows by class name. | Search | search-keys.sh (new) |
| Q335 | `once:` Cut, Copy, Paste and Select All work in the box although Menu has no Edit menu. | Search | search-keys.sh (new) |
| Q336 | `model:` Search lives on the main thread only; key-thread callbacks arrive there as events, so no mutex. | - | - |
| Q337 | `once:` the media hub and hardware keys start with Menu, not with the Media status item, because programs use `GSMediaControl` (MediaRemote/PROTOCOL.md) whether the item shows. See S9 note below. | System | t_MediaHub (port) |
| Q338 | `once:` volume keys unmute first, snap to a 1/16 grid and run on one serial queue, since the sound backends are not thread safe. | Shortcuts | t_MediaKeys (new) |
| Q339 | `once:` sound and backlight backends are probed in the background at start; a key before the probe ends does nothing. | Shortcuts | t_MediaKeys (new) "before the probe" |
| Q340 | `once:` brightness never goes below 1%. | Shortcuts | t_MediaKeys (new) |
| Q341 | `once:` WLAN and rfkill keys only on the BSDs; Linux's kernel handler already switches radios. | Shortcuts | t_MediaKeys (new) |
| Q342 | `once:` the mic mute key toggles only the capture switch; the kernel drives the LED. | Shortcuts | t_MediaKeys (new) |
| Q343 | `once:` backlight backends per system (sysfs, backlight(9), wscons), nil without write access; candidates to move into `Libraries/` next to the Brightness item's. | Shortcuts | t_Backlight (new, stand-in device paths) |
| Q344 | `model:` MPRIS calls are asynchronous on the main loop's D-Bus file descriptor with a 1 s reply timeout, so no worker thread is needed and nothing blocks the bar. | D-Bus | t_MPRISMediaController (port, fake player) |
| Q345 | `once:` only the six transport commands, only to known `org.mpris.MediaPlayer2.*` names: a caller must not reach anything else on the bus. | System | t_MPRISMediaController "refused commands, refused names" (port) |
| Q346 | `once:` the bare `org.mpris.MediaPlayer2.` name is not a player. | System | t_MPRISMediaController (new case) |
| Q347 | `model:` ListNames at connect plus NameOwnerChanged and PropertiesChanged pushes replace the 5 s full read; a refused match rule is logged at start. | System | t_MPRISMediaController "player started before Menu" (new case) |
| Q348 | `once:` the NameOwnerChanged rule is written without `arg0prefix`, which dbus-daemon refuses for plain arg0. | D-Bus | t_MPRISMediaController (port) |
| Q349 | `model:` the bus fd is watched by the main run loop (no worker, no wake pipe, no 250 ms fallback); libdbus's queue is dispatched until empty. | D-Bus | t_MenuDBusWakeups (port) |
| Q350 | `once:` a lost session bus empties the player list and is looked for again each second; `exit_on_disconnect` stays off. | D-Bus | t_MPRISMediaController "bus restart" (new case) |
| Q351 | `model:` no MPRIS worker thread, so no log line from another thread and no lock-order deadlock with the main thread. | - | - |
| Q352 | `once:` signals name senders by unique name; a table filled by the full read maps them to players, an unknown sender triggers a read, never a call inside dispatch. | System | t_MPRISMediaController (port) |
| Q353 | `once:` odd types, structs and unknown properties from foreign players are tolerated by the typed variant reader; defaults for identity and status. | D-Bus | t_MPRISMediaController "odd values" (new case) |
| Q354 | `model:` no thread to join, so no condition wait for its exit. | - | - |
| Q355 | `model:` the one Distributed Objects thread registers every name, the hub's too, and owns every NSConnection, so the lock-order deadlock cannot occur (candidate 9). | Native source | t_MenuDOWorker (port); t_MediaHub (port) |
| Q356 | `cause:` Player (this repository) announces start, pushes every change and is noticed gone by connection death, so the 2 s and 60 s polls go; the old Menu gains too. | System | t_MediaHub (port, no poll interval) |
| Q357 | `once:` a native player is subscribed by name, since an NSConnection cannot be encoded across Distributed Objects on this runtime. | System | t_MediaHub "subscribe" (new case) |
| Q358 | `model:` native player calls run on the DO thread, never on the main thread; an undeliverable message is dropped. | Native source | t_MediaHub "commands reach the player" (port) |
| Q359 | `once:` current player: the picked one while it exists, else a playing one, else the first; a vanished pick is forgotten. Pure rule. | System | t_MediaHub "usePlayer" (port) |
| Q360 | `once:` the player list travels as property-list text, `()` when empty, since returned collections arrive as proxies on this runtime. | System | t_MediaHub "onTheWire" (port) |
| Q361 | `model:` the hub keeps player state as a value and notifies only when it differs from the last one. | System | t_MediaHub "no change, no notification" (new case) |
| Q362 | `once:` backend work stays off the main thread; the results are posted on the main thread so status items redraw there. | Shortcuts | t_MediaKeys (new) "notification on main" |

Rows: 145 (Q218 to Q362).

## Fixes at the cause that need another repository (owner to decide)

1. libs-gui (Q220): order out the first-level dropdown when tracking ends
   under the default `NSMenuInterfaceStyle`, as it does for the other
   style. The Bar UI keeps its own close until it lands; the old Menu gains.
2. gershwin-eau-theme (Q241): end the menu tracking loop when an item is
   chosen with Return, instead of waiting for a button release. The rewrite
   keeps the release until then and must work under the GNUstep theme too.
3. gershwin-eau-theme, GershwinBehaviors.bundle (Q222, optional): the menu
   client could push item states after each event loop turn, so Menu needs
   no request at the press. Only worth it if the R0.7 numbers show the
   press-time request is slow; otherwise the once-per-press request stays.
4. gershwin-windowmanager (Q305, optional): give the keyboard back to the
   previously focused window when an unmanaged window of Menu lets it go,
   instead of leaving it at the root. Menu's focus return stays as the
   fallback.
5. libs-back (Q240, optional): deliver key presses to a program that has
   no key window but holds a keyboard grab. Unlikely to be accepted as
   is; the X-thread grab stays.

Q356 (Player pushes, no polls) is in this repository (`Player/`,
`MediaRemote/`) and needs no outside answer.

## Where this card disagrees with the plan

- **S9, MPRIS and the media status item.** PLAN slice S9 leaves open
  whether MPRIS belongs in the media status item. The code answers it: the
  hub (MPRIS plus the native player) also serves `GSMediaControl` over
  Distributed Objects to programs (MediaRemote/PROTOCOL.md, Player calls
  `refresh` on it), and commit 75169c32 moved it out of the extra because
  media handling worked only while the extra was shown (Q337). It must
  stay outside the status item. The Phase 2 table has no module for it;
  today it is about 1,800 lines (MPRISMediaController 1,093, MediaHub
  714). Proposal: a "Media" module of about 500 lines once the worker
  thread, wake pipe and polls go (Q344, Q349, Q356), or a small separate
  service outside Menu; the rows above use "System" until the owner
  decides.
- **Shortcuts budget.** The Phase 2 Shortcuts module (650 lines) is meant
  to hold the grab set, the hardware keys and the open-menu keyboard
  (Q240); the shortcut parsing of foreign programs (Q233 to Q237) is
  placed in the DBusMenu source instead, where its input comes from.
- **Candidate 3 scope.** The key thread of `X11ShortcutManager` and the
  separate connection of `MenuTrackingKeyboard` are two more X
  connections besides the window scanner. Q240, Q249 and Q257 assume they
  all become the single X thread of candidate 3; ARCHITECTURE.md should
  say that the X thread also owns key grabs and key events.

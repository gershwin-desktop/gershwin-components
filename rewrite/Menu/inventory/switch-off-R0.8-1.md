# Switch-off check R0.8-1: rows tested by unit tests

Card R0.8-1 of `rewrite/Menu/TASKS.md`. For each row of `QUIRKS.md` whose
"Test today" names a `t_*` unit test, the row's special case was switched
off in a scratch copy of `Menu/` (`/tmp/wa/r08u/Menu` in the chroot, copied
from `/tmp/wa/gc/Menu`), only the named unit test was built
(`gmake -j4 t_Name` in `Menu/Tests/Unit`, or `ToolkitModules/tests/Unit`
for `t_Gad` and `t_QtStub`) and run with `DISPLAY` on a private Xvfb (:251)
and `FONTCONFIG_FILE=/System/Library/Preferences/fonts.conf`; then the file
was copied back and checked clean with `cmp`. `Menu/` itself was never
changed.

Red means a "Failed test" line, a crash, a hang or a failed build caused by
the change. The number after "red" is the count of failed tests, with the
test file line in brackets when there was one.

Baseline before any change: every named test green with no warnings
(t_PrimaryMonitorLive skips itself without `PRIMARY_MONITOR_LIVE_DISPLAY`;
the "localized gtk accelerator labels" set of t_ShortcutParsing skips
because the GTK German catalogue is not installed in the chroot;
t_TintedMenuItemCell needs `obj/Icons` from a Menu build, copied from the
gc build).

Totals: 131 rows name a unit test or were looked at; 113 tried with 156
switch-offs; 133 switch-offs red, 23 green (findings below); 18 rows not
tried.

| Id | What was switched off (file, symbol, the change) | Test run | Red? | Note |
|----|--------------------------------------------------|----------|------|------|
| Q001 | MenuBarStateMachine.m MenuBarTrackingEndsWith: nil ended menu returns NO instead of barTracked | t_MenuBarStateMachine | yes | 1 (463) |
| Q003 | MenuBarStateMachine.m MenuBarPlanForAwaitTick: never ContinueAwaiting (if (0 && attempts<max)) | t_MenuBarStateMachine | yes | 2 |
| Q004a | MenuWindowMemory.m remembersWindow: lifetime ignored (if (1)) | t_MenuWindowMemory | yes | 1 (24) |
| Q004b | MenuBarStateMachine.m awaitMenusOfWindow: windowRecentlyHadNoMenus check skipped | t_MenuBarStateMachine | yes | 1 (210) |
| Q004c | MenuWindowMemory.m rememberWindow: capacity eviction off | t_MenuWindowMemory | yes | 2 |
| Q005 | MenuBarStateMachine.m planFocus: shownMenusMatchMenusOfWindow skip removed (&& 0) | t_MenuBarStateMachine | yes | 1 (281) |
| Q006 | MenuBarStateMachine.m planFocus: owner check dropped (if (1) return) | t_MenuBarStateMachine | yes | 1 (296) |
| Q008 | MenuBarStateMachine.m planFocus: application menus of a program without windows skipped (if (0)) | t_MenuBarStateMachine | yes | 2 |
| Q008b | MenuUtils.m isRealApplicationWindow:onDisplay: XGetWindowAttributes compared with Success again (the d8a663b7 bug) | t_MenuUtilsWindows | yes | 1 (95) |
| Q011 | MenuQuitPolicy.m MenuHasQuit: depth-0 skip of Menu's own items (command item, MenuQuitAddedMenuMarker) off | t_MenuQuitPolicy | yes | 1 (123); AppMenuWidget re-insert / topLevelMenusMatch filter not linked |
| Q016 | MenuApplicationActivation.m MenuWindowlessProcessForExecutable: processes owning windows not skipped | t_MenuApplicationActivation | yes | 2; the _ACTIVATE_APPLICATION request and the menu swap in AppMenuWidget not tested |
| Q016b | MenuApplicationActivation.m MenuBundleExecutablePath: realpath not applied | t_MenuApplicationActivation | no | the test's bundle executable has no symlink to resolve |
| Q018a | MenuTransientOwner.m MenuTransientOwnerOfWindow: WM_TRANSIENT_FOR never read (returns 0) | t_MenuTransientOwner | yes | 1 (60) |
| Q018b | MenuBarStateMachine.m planFocus: dialog owner lookup skipped | t_MenuBarStateMachine | yes | 1 (276) |
| Q021 | MenuBarStateMachine.m MenuBarPlanForNoActiveWindow: keyboard window not followed | t_MenuBarStateMachine | yes | 1 (328) |
| Q023 | MenuBarStateMachine.m planFocus: isMenuWindow early return removed | t_MenuBarStateMachine | yes | 1 (151) |
| Q031 | MenuBarStateMachine.m planFocus: added menu / TakeQuitKeyWhileAwaiting block removed | t_MenuBarStateMachine | yes | 3 |
| Q033 | MenuBarStateMachine.m MenuBarPlanForNoActiveWindow: menus-stay return removed | t_MenuBarStateMachine | yes | 1 (313) |
| Q037 | MenuBarStateMachine.m MenuBarPlanForAwaitTick: late-end guard (state.window != window) removed | t_MenuBarStateMachine | yes | 1 (374) |
| Q040 | MenuBarStateMachine.m MenuBarPlanForApplicationMenus: FollowWindow for frontmost pid removed | t_MenuBarStateMachine | yes | 2 |
| Q041 | MenuBarStateMachine.m MenuBarActiveWindowFilterPassesChange: repeat filter removed (if (0)) | t_MenuBarStateMachine | yes | 3 (one unused-variable warning from the change) |
| Q041b | MenuBarStateMachine.m MenuBarActiveWindowFilterPassesChange: window 0 no longer resets the filter (sawNoWindow/lastForwarded lines removed) | t_MenuBarStateMachine | yes | 2; first try (afterNoWindow = NO alone) stayed green because lastForwarded=0 makes afterNoWindow redundant |
| Q042 | MenuWindowWatchdog.m kUnmappedTicksBeforeClear 2 -> 1 (no grace tick) | t_MenuWindowWatchdog | yes | 3 |
| Q042b | MenuWindowWatchdog.m MenuWatchdogInspectionFor: existence-only check for the active window with a menu off | t_MenuWindowWatchdog | yes | 1 (50) |
| Q043 | MenuTransientOwner.m MenuTransientOwnerWithMenu: self/cycle guard reduced to owner == 0 | t_MenuTransientOwner | yes | 1 (41) |
| Q044 | MenuTransientOwner.m MenuTransientOwnerWithMenu: walk limited to depth 1 instead of maxDepth | t_MenuTransientOwner | yes | 1 (31) |
| Q049 | MenuXErrorTrap.m MenuXErrorTrapHandler: BadWindow/BadDrawable no longer dropped | t_MenuXErrorTrap | yes | 1 (120) |
| Q049b | MenuXErrorTrap.m MenuXErrorTrapHandler: trap no longer limited to its own connection | t_MenuXErrorTrap | yes | 3 |
| Q058 | MenuUtils.m isRealApplicationWindow:onDisplay: override-redirect, managed (WM_STATE/_GNUSTEP_WM_ATTR) and window-type filters off | t_MenuUtilsWindows | no | only the accepting case is tested |
| Q060a | MenuUtils.m isDialogWindow:onDisplay: returns NO at once | t_MenuUtilsWindows | no | detection untested, as the row says |
| Q060b | MenuBarStateMachine.m planFocus: dialog-of-shown-program rule off (0 &&) | t_MenuBarStateMachine | yes | 1 (267) |
| Q061 | MenuUtils.m findDesktopWindow: desktop type never matched | t_MenuUtilsWindows | yes | 1 (68) |
| Q061b | MenuUtils.m isDesktopWindow:onDisplay: desktop type never matched | t_MenuUtilsWindows | no | isDesktopWindow untested, as the row says |
| Q062a | MenuUtils.m _getApplicationNameForWindow: WM_CLASS not read | t_MenuUtilsWindows | yes | 1 (117) |
| Q062b | MenuUtils.m _getApplicationNameForWindow: class-name table off (return className first); _normalizeAppName GIMP/System Preferences and " - " rules off | t_MenuUtilsWindows | no | table and title rule untested, as the row says |
| Q063 | MenuUtils.m _getApplicationNameForWindow: per-field XFree replaced by XFreeStringList on the stack hint (the old bug) | t_MenuUtilsWindows | yes | abort (rc 134, "invalid pointer") after 8 passes |
| Q064 | MenuUtils.m isWindowValid: compared with Success again | t_MenuUtilsWindows | yes | 3 |
| Q066 | MenuUtils.m isWindowMapped:onDisplay: IsViewable replaced by "not IsUnmapped" (IsUnviewable counts as mapped) | t_MenuUtilsWindows | no | no window under an unmapped ancestor in the test |
| Q067 | MenuUtils.m getAllWindows: viewable/InputOutput/override-redirect filter off | t_MenuUtilsWindows | no | test only checks count > 0 |
| Q070 | MenuBarGeometry.m MenuBarPointOffTopEdge: point never moved (if (0)) | t_MenuBarGeometry | yes | 2 |
| Q070b | MenuBarGeometry.m MenuBarPointOffRightEdge: point never moved | t_MenuBarGeometry | yes | 1 (126); the callers (AppMenuWidget, MenuController, RoundedCornersView, GSExtrasMenuView hit tests) are not linked |
| Q072 | MenuBarLayout.m layoutForBarWidth: extras never collapse first (loop only tries collapsed == 0) | t_MenuBarLayout | yes | 1 (81); the folding in AppMenuWidget is not linked |
| Q075 | PrimaryMonitor.m PrimaryMonitorChooseIndex: the monitor at the root origin no longer preferred without a primary | t_PrimaryMonitor | yes | 1 (34); MenuController's re-read on a RandR change not linked |
| Q076 | MenuBarGeometry.m MenuBarScaleForMonitor: DPI used even when monitors do not differ (the 71c86e1d bug) | t_MenuBarGeometry | yes | 2 |
| Q079 | MenuBarGeometry.m MenuBarGeometryForMonitor: strut computed from the flipped window frame instead of the X geometry | t_MenuBarGeometry | yes | 3; MenuController.m:601-611 (the strut update itself) not linked |
| Q088 | MenuBarGeometry.m MenuBarSlideInTop: round() removed | t_MenuBarGeometry | yes | 2; the slide-in timer in MenuController not linked |
| Q093 | PrimaryMonitor.m StrutValue: ceil replaced by truncation | t_PrimaryMonitor | yes | 1 (121) |
| Q094 | MenuBarGeometry.m MenuBarGeometryForMonitor: height no longer multiplied by scale | t_MenuBarGeometry | yes | 2 |
| Q095 | CustomMenuPanel.m MenuGradientView isOpaque returns NO | t_MenuBarBackground | yes | 1 (92) |
| Q095b | CustomMenuPanel.m MenuGradientView displayRectIgnoringOpacity: repaint not widened to bounds | t_MenuBarBackground | yes | 1 (105) |
| Q099 | MenuBarLayout.m layoutForBarWidth: room of the title overflow item not counted | t_MenuBarLayout | yes | 1 (105) |
| Q108 | MenuPushGate.m offerPushFrom: every push applied at once (gate off) | t_MenuPushGate | yes | 2; GNUStepMenuImporter's dispatch_after wiring not linked |
| Q121 | MenuInfoSubmenu.m MenuInlineInfoSubmenu: Info/About item no longer renamed "About <name>" | t_MenuInfoSubmenu | yes | 6; GNUStepMenuImporter's call not linked |
| Q125 | MenuItemSubmenuSwizzle.m gw_setSubmenu: action/target never restored | t_ClockMenu (includes the file) | no | row says no direct test; t_ClockMenu only includes the swizzle |
| Q126 | MenuProtocolManager.m registerProtocolHandler:forType: late handler no longer given the widget | t_MenuProtocolManager | yes | 1 (58) |
| Q126b | MenuProtocolManager.m appMenuWidget getter calls itself (the 5cb088ec bug) | t_MenuProtocolManager | yes | no test passed, hung until the 300 s timeout (rc 124; the self-call became a loop, not a stack overflow) |
| Q135 | MenuDBusWakeups.m MenuDBusWakeupsHandled: no back-off after empty wakeups | t_MenuDBusWakeups | yes | 4; MenuController wiring not linked |
| Q156 | DBusMenuLayout.m fillLayoutItem: empty submenus never filled (AboutToShow + GetLayout skipped) | t_DBusMenuLayout | yes | 3 and the set aborted; DBusMenuImporter's call not linked |
| Q161 | MenuUtils.m windowsNoLongerExisting: never names a window | t_MenuUtilsWindows | yes | 1 (130); the importers' 30 s cleanup timers themselves are not linked by any unit test |
| Q162 | DBusMenuLayout.m currentIdForTitlePath: always nil (current id never looked up) | t_DBusMenuLayout | yes | 4; DBusMenuActionHandler's tag fallback not linked |
| Q162b | DBusMenuLayout.m currentIdForTitlePath: empty submenu on the path not refetched | t_DBusMenuLayout | yes | 2 |
| Q171 | MenuUtils.m getAllWindows: XQueryTree compared with Success again | t_MenuUtilsWindows | yes | 1 (65); GTKMenuImporter's XQueryTree fallback itself is not linked by any unit test |
| Q172 | MenuDBusWakeups.m MenuDBusWakeupsSocketFailed: source no longer switched to polling | t_MenuDBusWakeups | yes | 1 (56) |
| Q186 | GTKActionTarget.m GTKActionTargetResolve: unity. prefix not handled | t_GTKActionTarget | yes | 2; GTKActionHandler (desktop-startup-id) not linked |
| Q186b | GTKActionTarget.m GTKActionTargetResolve: /com/canonical/menu/ window mapping off | t_GTKActionTarget | yes | 1 (67) |
| Q187 | GTKActionTarget.m GTKActionTargetResolve: gedit paths off (gedit = NO) | t_GTKActionTarget | yes | 2 |
| Q188 | GTKActionTarget.m GTKActionTargetResolve: window path read at the key no longer preferred | t_GTKActionTarget | yes | 2; X11ShortcutManager's order (GTK Actions first, then Unity clicked) not linked |
| Q192 | ToolkitModules/core/node.c gad_node_signature: state always mixed in (with_state ignored) | t_Gad | yes | 1 (79); poller.c tick not linked by any test |
| Q198 | ToolkitModules/core/bridge.m ItemsForNode: shortcutViaMenu no longer set | t_Gad | yes | 1 (148) |
| Q198b | ToolkitModules/core/node.c gad_node_set_accel: printable Latin-1 filter off | t_Gad | yes | 2 |
| Q198c | ToolkitModules/core/node.c gad_node_set_accel: Control no longer mapped to Command | t_Gad | yes | 3 |
| Q199 | ToolkitModules/core/node.c gad_parse_accel_label: translated modifier names ignored | t_Gad | yes | 1 (65); gtk/module.c resolution order not linked |
| Q210 | ToolkitModules/qt/qtplugin.c qt_plugin_instance: dladdr of qt_plugin_instance instead of the anchor (the old bug) | t_QtStub | yes | 1 (88) |
| Q225 | MenuContentsMatch.m MenuContentsMatch: tags and representedObject compared too | t_MenuContentsMatch | yes | 1 (45); GNUStepMenuImporter dedupe / AppMenuWidget use not linked |
| Q230 | MenuShortcutItems.m MenuShortcutItemsCollect: target == handler filter off | t_ShortcutReregistration | yes | 2 (83, 95) |
| Q235 | DBusMenuShortcutParser.m parseKeyCombo: GTK angle-bracket format not recognised | t_ShortcutParsing | yes | 19 |
| Q235b | DBusMenuShortcutParser.m parseShortcutArray: nested array not unwrapped | t_ShortcutParsing | yes | 5 |
| Q236 | DBusMenuShortcutParser.m canonicalGTKKeyName: translated names never mapped back | t_ShortcutParsing | no | inconclusive: the "localized gtk accelerator labels" set is skipped here (GTK's German catalogue is not installed in the chroot) |
| Q237 | DBusMenuShortcutParser.m namedKeyEquivalentFor: table off (returns nil) | t_ShortcutParsing | yes | 2 (Page_Up/Page_Down; Up/Down/Delete still pass through the XStringToKeysym fallback) |
| Q237b | DBusMenuShortcutParser.m normalizeKeyName: F1-F35 mapping skipped | t_ShortcutParsing | no | the XStringToKeysym fallback gives the same "F5"; the table is redundant for every tested input |
| Q238 | DBusMenuShortcutParser.m shouldRegisterGlobalShortcutForKey: bare/Shift-only rule off | t_ShortcutParsing | yes | 2 |
| Q240 | MenuTrackingKeyboard.m MenuTrackingCharacterForKey: Control/Command chords no longer left alone | t_MenuTrackingKeyboard | yes | 1 (49); grab on own connection not linked-tested |
| Q240b | MenuTrackingKeyboard.m MenuTrackingCharacterForKey: keypad Enter/Up/Down cases removed | t_MenuTrackingKeyboard | yes | 2 |
| Q256 | MenuPowerKey.m MenuPowerKeyStep: release no longer asks | t_MenuPowerKey | yes | 1 (24); X11ShortcutManager's KeyReleaseMask not linked |
| Q266 | MenuBarStateMachine.m MenuBarPlanForAwaitTick: added menu at end of wait off | t_MenuBarStateMachine | yes | 1 (358) |
| Q269 | MenuQuitPolicy.m MenuQuitLabelMeansQuit: word list cut to quit/exit | t_MenuQuitPolicy | yes | 2 |
| Q269b | MenuQuitPolicy.m MenuQuitItemIsQuit: action ids (app.quit, unity.-quit, *.quit) ignored | t_MenuQuitPolicy | yes | 2 |
| Q269c | MenuQuitPolicy.m MenuQuitItemIsQuit: Cmd/Ctrl-Q key rule off | t_MenuQuitPolicy | yes | 1 (94) |
| Q270 | MenuQuitPolicy.m MenuQuitLabelMeansQuit: "exit <x>" and "... quit" also taken as Quit (the only-"quit "-takes-a-name rule loosened) | t_MenuQuitPolicy | yes | 2 |
| Q271 | MenuQuitPolicy.m MenuHasQuit: submenus not searched | t_MenuQuitPolicy | yes | 5 |
| Q272 | MenuQuitPolicy.m MenuQuitSkipsApplication: returns NO (terminal/Emacs list off) | t_MenuQuitPolicy | yes | 9 |
| Q273 | MenuQuitPolicy.m MenuQuitAddedQuitTakesKey: programHasMenus ignored (the pre-27036266 rule) | t_MenuQuitPolicy | yes | 1 (314); MenuQuitController's key removal not linked |
| Q274 | MenuQuitPolicy.m MenuQuitAddsMenuForRecord: gnustep key ignored | t_MenuQuitPolicy | yes | 3; the _GNUSTEP_WM_ATTR read in MenuQuitController not linked |
| Q275 | MenuQuitPolicy.m MenuQuitAddsMenuForRecord: no name needed (returns YES) | t_MenuQuitPolicy | yes | 2 |
| Q276 | MenuQuitPolicy.m MenuQuitApplicationName: reverse-domain rule off | t_MenuQuitPolicy | yes | 4 |
| Q276b | MenuQuitPolicy.m ReverseDomainProgram: lowercase-domain check off | t_MenuQuitPolicy | yes | 1 (145) |
| Q277 | MenuQuitPolicy.m MenuQuitApplicationName + MenuQuitFallbackName: .exe stripping off | t_MenuQuitPolicy | yes | 1 (283) |
| Q278 | MenuQuitPolicy.m MenuQuitFoldedName: spaces/hyphens/underscores kept | t_MenuQuitPolicy | yes | 1 (267); the file reads in MenuQuitController not linked (t_MenuDesktopEntryNames see Q278b) |
| Q278b | MenuDesktopEntryNames.m MenuDesktopEntryShortName: short-name rule off (long name kept) | t_MenuDesktopEntryNames | yes | 2 |
| Q279 | MenuQuitPolicy.m MenuQuitNameIsGeneric: only the empty name is generic (Java, interpreter list and versions off) | t_MenuQuitPolicy | yes | 5 |
| Q279b | MenuQuitPolicy.m MenuQuitTitleProgramPart: 32-character limit off | t_MenuQuitPolicy | yes | 1 (292) |
| Q281 | MenuQuitPolicy.m MenuQuitWindowsToClose: transient and not-deletable windows not skipped | t_MenuQuitPolicy | yes | 1 (170); WindowRecord/_NET_CLIENT_LIST reads not linked |
| Q285 | MenuQuitPolicy.m MenuQuitTakeQuitFromMenu: dangling separator not taken with Quit | t_MenuQuitPolicy | yes | 4; MenuQuitController's move/rename not linked |
| Q285b | MenuQuitPolicy.m MenuQuitTitleNamesApplication: exact title compare instead of ignoring case and spaces | t_MenuQuitPolicy | yes | 2 |
| Q286 | MenuQuitPolicy.m MenuQuitPutBack: "already has a Quit again" check off | t_MenuQuitPolicy | yes | 1 (233) |
| Q286b | MenuQuitPolicy.m MenuQuitPutBack: own label not restored | t_MenuQuitPolicy | yes | 1 (227) |
| Q291 | ProcessHogMonitor.m rowsForApplications:hogs: windowless hogs dropped | t_ProcessHogMonitor | yes | 4; ForceQuitPanel timer/queue not linked |
| Q292 | ProcessHogMonitor.m mayOffer: pid 1 allowed (<= 0) | t_ProcessHogMonitor | yes | 1 (134) |
| Q292b | ProcessHogMonitor.m mayOffer: other users allowed | t_ProcessHogMonitor | yes | 1 (135) |
| Q292c | ProcessHogMonitor.m mayOffer: zombies allowed | t_ProcessHogMonitor | yes | 1 (140) |
| Q293 | ProcessHogMonitor.m hogsAfterSample: start token no longer compared | t_ProcessHogMonitor | no | the test's reused pid has fewer ticks (100) than the old one (5000), so the ticks >= before guard already hides it; a reused pid with MORE ticks than the old process would catch it |
| Q293b | ProcessHogMonitor.m hogsAfterSample: canMeasureCPU without previous readings/elapsed | t_ProcessHogMonitor | no | with no previous readings "before" is nil, which already blocks the CPU figure; the first-sample condition is redundant as written |
| Q305 | MenuFocusReturn.m MenuFocusReturnTarget: keyboard given back even when another program holds it | t_MenuFocusReturn | yes | 1 (28); the _NET_ACTIVE_WINDOW pager request itself not tested |
| Q306 | MenuFocusReturn.m MenuFocusReturnAfterSearchResult: "run" results hand the keyboard back | t_MenuFocusReturn | yes | 1 (43) |
| Q306b | MenuFocusReturn.m MenuFocusReturnAfterSearchResult: openApplicationBundle: hands the keyboard back | t_MenuFocusReturn | yes | 1 (41) |
| Q307 | ActionSearchFocus.m ActionSearchClosesOnFocusLoss: settling phase closes too | t_ActionSearchFocus | yes | 1 (33); the 50 ms timer and showings counter in ActionSearch not linked |
| Q317 | ActionSearchFocus.m ActionSearchClosesOnFocusLoss: results list taking the key closes the box | t_ActionSearchFocus | yes | 1 (36) |
| Q344 | MPRISMediaController.m kCallTimeoutMS 1000 -> -1 (libdbus default, 25 s) | t_MPRISMediaController | no | the fake player always answers; no test has a player that does not answer |
| Q345 | MPRISMediaController.m sendCommand:toPlayerWithBusName: six-command allow list off | t_MPRISMediaController | yes | 1 (550) |
| Q345b | MPRISMediaController.m sendCommand:toPlayerWithBusName: org.mpris.MediaPlayer2. prefix check off | t_MPRISMediaController | no | the known-player check refuses the same names; the test has no known player outside the prefix (cannot have one, players are found by that prefix), so the prefix check is redundant as tested |
| Q354 | MPRISMediaController.m stop: wait on the _workerEnded condition removed | t_MPRISMediaController | no | "stops without hanging" passes as well when stop does not wait at all; no test checks the worker is gone when stop returns |
| Q356 | MediaHub.m pollNativePlayer: proxy kept after the player stops answering | t_MediaHub | no | no test makes the native player quit or stop answering (the intervals are untested too, as the row says |
| Q358 | MediaHub.m sendToCurrentPlayer:native: native command run on the calling (main) thread instead of the native queue | t_MediaHub | no | commands still reach the fake player; no test checks the main thread is never blocked |
| Q359 | MediaHub.m rebuild: a picked player that is gone is not forgotten | t_MediaHub | no | no test removes a picked player |
| Q359b | MediaHub.m rebuild: playing player not preferred over the first | t_MediaHub | no | no test has two players with one playing |
| Q360 | MediaHub.m playersPropertyList: empty list sent as "[]" instead of "()" | t_MediaHub | yes | 1 (334) |
| Q363 | TintedMenuItemCell.m UpdateHighlightedItemImage: unnamed (application) icons tinted too | t_TintedMenuItemCell | yes | 1 (124) |
| Q363b | TintedMenuItemCell.m TintedMenuImage: only the first rep tinted | t_TintedMenuItemCell | yes | 6 (needs ../../obj/Icons/cpu.tiff from a Menu build; copied from the gc build) |
| Q386 | GSExtrasMenuView.m layout: startSlideFrom:reached: not called | t_ExtrasMenuViewWidths | yes | 3 (two unused-variable warnings from the change) |
| Q387 | GSExtrasMenuView.m keepRightEdge: anchor ignored | t_ExtrasMenuViewWidths | yes | 8 |
| Q388 | GSExtrasMenuView.m GSTheme proposedTitleWidth:forMenuView: class check off | t_ExtrasMenuViewWidths | yes | only by exception: the plain NSMenuView does not answer -widthProvider, the set aborts ("Failed set") before its last PASS; no Failed test line |
| Q390 | MenuExtras/ClockExtra/ClockExtra.m menu: one World Clock submenu shared by every build (the bbff241b bug) | t_ClockMenu | yes | 6 and a failed set |
| Q396 | MenuPowerKey.m MenuPowerKeyStep: long-press timer shuts down whatever the phase | t_MenuPowerKey | yes | 2; evdev reading in MenuController not linked |
| Q399a | MenuCloseKey.m MenuEventClosesWindow: returns NO (Command-W off) | t_AboutComputerPanel | yes | 1 (64); Force Quit panel itself untested |
| Q399b | MenuCloseKey.m MenuEventClosesWindow: Shift/Control no longer excluded | t_AboutComputerPanel | no | no test sends Shift-Command-W or Control-Command-W |
| Q407 | MenuPowerKey.m MenuPowerKeyStep: second press report restarts timing (the 0dd99a63 bug) | t_MenuPowerKey | yes | 2 |
| Q408 | AboutComputerInfo.m AboutOSDescription: sysname fallback off | t_AboutComputerInfo | yes | 1 (35) |
| Q408b | AboutComputerInfo.m AboutOSDescription: PRETTY_NAME fallback off | t_AboutComputerInfo | no | no test has an os-release with PRETTY_NAME but no NAME |
| Q409 | AboutComputerInfo.m AboutProcessorFromCompatible: chip-maker check off (first entry with a comma wins) | t_AboutComputerInfo | yes | 4 |
| Q409b | AboutComputerInfo.m AboutCoreFromModel: revision suffix kept | t_AboutComputerInfo | yes | 1 (62) |
| Q410 | AboutComputerInfo.m AboutPiMarketedMemory: 1/16 tolerance off (exact power of two only) | t_AboutComputerInfo | yes | 1 (89) |
| Q411 | AboutComputerInfo.m AboutHypervisorName: always nil | t_AboutComputerInfo | yes | 4; CPUID reading itself untested |
| Q412 | AboutComputerInfo.m AboutSerialNumberRootCommand: asked even when the serial file is readable | t_AboutComputerInfo | no | no test calls AboutSerialNumberRootCommand (and the tests run as root here, where it returns nil first); the sudo -A flow in AboutComputerPanel is untested |
| Q413 | AboutComputerInfo.m AboutUsableSerial: "To Be Filled..." placeholders hidden (the old behavior) | t_AboutComputerInfo | yes | 1 (113) |
| Q414 | AboutComputerInfo.m AboutCPUInfoSerial: always nil | t_AboutComputerInfo | yes | 1 (108) |
| Q417 | AboutComputerInfo.m AboutDiskSizeDescription: powers of 1024 instead of 1000 | t_AboutComputerInfo | yes | 5; f_bavail in the static CurrentStartupDisk untested |
| Q417b | AboutComputerInfo.m AboutDiskDescription: full disk no longer "0 GB" | t_AboutComputerInfo | yes | 1 (144) |
| Q418 | AboutComputerInfo.m AboutDisplayServerName: X.Org vendor string not shortened | t_AboutComputerInfo | yes | 1 (131); Wayland via XDG_SESSION_TYPE in the static CurrentDisplayServer untested |
| Q424 | MenuBarStateMachine.m MenuBarStartupStepFor: no TryAgain, stop at once | t_MenuBarStateMachine | yes | 2 |
| Q428 | MenuInstanceTakeover.m MenuExecutablePathFromLink: " (deleted)" not stripped | t_MenuInstanceTakeover | yes | 1 (45) |
| Q428b | MenuInstanceTakeover.m MenuPreviousInstanceToTerminate: same-executable check off | t_MenuInstanceTakeover | yes | 2; live takeover untested |
| Q446 | MenuItemsFolder.m Scan: 100-entry cap off | t_MenuItemsFolder | yes | 2 |
| Q446b | MenuItemsFolder.m Scan: hidden files kept | t_MenuItemsFolder | yes | 1 (115) |
| Q446c | MenuItemsFolder.m Scan: bundles shown as folders | t_MenuItemsFolder | yes | 2 |
| Q446d | MenuItemsFolder.m Scan: sort without lowercasing | t_MenuItemsFolder | yes | 1 (115) |
| Q447 | ../Sound/JackSupport.m openWithServerName:clientName: socket probe result ignored (jack_client_open called without a listening server) | t_JackSupport | no | the test checks serverSocketAcceptsAtPath: alone, never that openWithServerName refuses before libjack when nothing listens |

## Rows not tried

| Id | Reason |
|----|--------|
| Q045 | Not switchable without rewrite: it is the basis of the bar state model itself (MenuBarStateMachine as a whole). |
| Q090 | Only t_PrimaryMonitorLive covers it, and it needs a disposable dummy Xorg (`PRIMARY_MONITOR_LIVE_DISPLAY`) whose monitors it changes; the allowed private Xvfb has fixed monitors and cannot show the difference. |
| Q091 | Same as Q090 (t_PrimaryMonitorLive only). |
| Q232 | Special case (Control shown as Command) lives in DBusMenuParser.m / GTKMenuParser.m, which no unit test links. |
| Q234 | Batch registration and unregistering live in DBusMenuParser.m, which no unit test links. |
| Q242 | Special case lives in X11ShortcutManager.m, which no unit test links. |
| Q244 | Special case lives in X11ShortcutManager.m, which no unit test links. |
| Q252 | Special case lives in X11ShortcutManager.m, which no unit test links. |
| Q302 | No test named ("Test today" is "none"). |
| Q304 | Key routing lives in MenuApplication.m, which no unit test links. |
| Q365 | Special case lives in GSMenuExtraInstance.m, which no unit test links. |
| Q372 | Special case lives in MenuExtraManager.m, which no unit test links. |
| Q373 | t_ExtrasBarLayout is a model with its own constants and links no old code; nothing to switch off. |
| Q375 | Same as Q373. |
| Q376 | Special case lives in MenuExtraManager.m, which no unit test links. |
| Q415 | The kenv/sysctl/ToolPath branch compiles only on the BSDs; the Linux chroot never builds it. |
| Q444 | Date rules live in AppMenuWidget.m / MenuController.m, which no unit test links. |
| Q450 | Umbrella row; its parts were tried as Q018, Q041, Q043/Q044 and Q060. |

## Rows whose tests stayed green

What a test would need to catch each:

- Q016b (MenuBundleExecutablePath realpath): a bundle whose executable is a symlink, checked to resolve to the target.
- Q058 (MenuUtils isRealApplicationWindow filters): an override-redirect window, an unmanaged window (no WM_STATE, no _GNUSTEP_WM_ATTR) and a dock or tooltip type window, each rejected.
- Q060a (isDialogWindow): windows with _NET_WM_WINDOW_TYPE_DIALOG, with WM_TRANSIENT_FOR, with _NET_WM_STATE_MODAL, and one caught by the WM_CLASS rule, each detected; a plain window not.
- Q061b (isDesktopWindow): a desktop type window checked with isDesktopWindow (only findDesktopWindow is tested).
- Q062b (class-name table, _normalizeAppName): windows with the table's classes (e.g. gimp, inkscape) and titles of the "Document - Program" shape, checked for the expected names.
- Q066 (isWindowMapped IsViewable): a mapped window under an unmapped parent, checked as not mapped.
- Q067 (getAllWindows filter): an override-redirect window and an InputOnly window created by the test, checked to be left out (the test only checks the count is above zero).
- Q125 (gw_setSubmenu restore): an item with action and target given a submenu, checked to keep both (the row names no direct test; t_ClockMenu only includes the file).
- Q236 (canonicalGTKKeyName): inconclusive here; the test's set needs GTK's German catalogue, which the chroot lacks. Run where it is installed, or give the test its own translated names.
- Q237b (normalizeKeyName F1-F35): a key name the XStringToKeysym fallback does not turn into the same F-key name (the table is redundant for every tested input).
- Q293 (hogsAfterSample start token): a reused pid whose new process has MORE ticks than the old one, so the ticks guard does not hide it.
- Q293b (canMeasureCPU first sample): not catchable as written; "before" is nil without previous readings, which already blocks the CPU figure. The condition is redundant.
- Q344 (MPRIS call timeout): a fake player that does not answer, checked to be given up within about one second.
- Q345b (mpris prefix check): redundant as tested; players are found by that prefix, so the known-player check refuses the same names. A test would need a known player under another name.
- Q354 (stop waits for the worker): a check that the worker thread has ended when stop returns.
- Q356 (MediaHub proxy dropped): a native player that quits or stops answering, checked to be dropped.
- Q358 (native command on its queue): a native player that blocks on a command, checked that the main thread goes on.
- Q359 (picked player forgotten): a picked player removed, checked that the hub forgets it.
- Q359b (playing player preferred): two players, the second playing, checked that the playing one is chosen.
- Q399b (Close key modifiers): Shift-Command-W and Control-Command-W, checked not to close the window.
- Q408b (PRETTY_NAME fallback): an os-release with PRETTY_NAME but no NAME.
- Q412 (AboutSerialNumberRootCommand): a call of the function as a non-root user with a readable serial file, checked to return nil.
- Q447 (JackSupport socket probe): openWithServerName:clientName: with nothing listening, checked to refuse before libjack is called (the test checks serverSocketAcceptsAtPath: alone).

Also green but noted with a red: Q041b's first try (setting afterNoWindow
to NO alone) stayed green because lastForwarded = 0 already makes it
redundant; the second try (removing the sawNoWindow/lastForwarded lines)
was red.

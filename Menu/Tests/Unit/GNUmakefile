include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_TintedMenuItemCell t_ShortcutReregistration t_BatteryRefresh t_CPUGovernorBackend t_WorldClockList t_ClockMenu t_WLANMenuListPolicy t_DBusMenuLayout t_MenuContentsMatch t_LidCloseOnce t_BatteryLidMenuItem t_MenuBarLayout t_ExtrasBarLayout t_ExtrasMenuViewWidths t_MPRISMediaController t_MediaHub t_MenuUtilsWindows t_MenuFocusReturn t_MenuTrackingKeyboard t_CaptivePortalBlock t_CaptivePortalWISPr t_JackSupport t_JackSupportLive t_SoundJackSettingsModel t_ALSABackendJack t_SoundJackAlertPolicy t_JackSupervisor t_JackSupervisorLive t_MenuInstanceTakeover t_MenuXErrorTrap t_MenuWindowWatchdog t_ProcessHogMonitor t_PrimaryMonitor t_PrimaryMonitorLive t_MenuBarGeometry t_NotificationCenter t_NotificationBus t_NotificationText t_NotificationIcon t_NotificationStackLayout t_NotificationShape t_ShortcutParsing t_GTKActionTarget t_MenuQuitPolicy t_MenuInfoSubmenu t_MenuApplicationActivation t_MenuTransientOwner t_MenuBarStateMachine t_MenuDBusWakeups t_ActionSearchFocus t_MenuProtocolManager t_MenuWindowMemory t_MenuPushGate t_MenuPowerKey t_MenuDesktopEntryNames t_MenuItemsFolder t_AboutComputerInfo t_AboutComputerPanel t_BluetoothMenuState t_MenuBarBackground t_MenuBarItemsDrawing t_RAMUsage t_MenuInspector t_MenuProcessLiveness t_MenuDOWorker t_MenuClientPort t_DBusMenuItemState t_MenuExtraEnabledPreference t_CrashHandler t_MenuTerminationSignals t_MenuKeycodes t_MediaKeyTransport t_ExtraTick t_DBusSubmenuAboutToShow t_WLANExtraCommands t_MenuClientReach t_MenuWorkspaceApplication

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I../..
# Testing.h releases its own objects, so the tests are built without ARC.
ADDITIONAL_OBJCFLAGS += -fobjc-runtime=gnustep-2.0 -Wno-unused-parameter
ADDITIONAL_INCLUDE_DIRS += -I../.. -I../../MenuExtras/BatteryExtra
# GUI tools start in the plain theme (GSTestPlainTheme.h says why)
ADDITIONAL_INCLUDE_DIRS += -I../../../Tests

# BatteryExtra.m's default -createLidArmerWithUnsupportedReason: references
# EnergyLidBackend, so any tool linking the real BatteryExtra.m needs it too
# even when a test subclass overrides that one method and never calls it -
# the class reference is still an undefined symbol at link time otherwise.
# EnergyLidBackend.m's dbus_* calls are behind #if defined(__linux__); only
# that platform needs libdbus to link this test tool.
LIDBACKEND_UNAME_S := $(shell uname -s)

t_TintedMenuItemCell_OBJC_FILES = t_TintedMenuItemCell.m
t_TintedMenuItemCell_TOOL_LIBS += -lgnustep-gui

t_ShortcutReregistration_OBJC_FILES = t_ShortcutReregistration.m

# The extra and the context it repaints through are ARC in Menu; the test
# tool itself stays non-ARC.  Per-file flags are keyed by the path exactly as
# listed above, or they are silently ignored.
ARCFLAGS = -fobjc-arc -fobjc-arc-exceptions
t_BatteryRefresh_OBJC_FILES = t_BatteryRefresh.m \
	../../GSMenuExtraContext.m \
	../../MenuExtras/BatteryExtra/BatteryExtra.m
../../GSMenuExtraContext.m_FILE_FLAGS += $(ARCFLAGS)
../../MenuExtras/BatteryExtra/BatteryExtra.m_FILE_FLAGS += $(ARCFLAGS)
t_BatteryRefresh_TOOL_LIBS += -lgnustep-gui
# The extra's Power Mode submenu calls CPUGovernorBackend on a dispatch
# queue; link the backend source rather than the library so the test
# needs nothing installed.
t_BatteryRefresh_OBJC_FILES += ../../../Energy/CPUGovernorBackend.m
t_BatteryRefresh_OBJCFLAGS += -I../../../Energy
t_BatteryRefresh_TOOL_LIBS += -ldispatch
t_BatteryRefresh_OBJC_FILES += ../../../Energy/EnergyLidCloseOnce.m ../../../Energy/EnergyLidBackend.m
../../../Energy/EnergyLidBackend.m_FILE_FLAGS += $(ARCFLAGS)
# The extra asks pmset whether the computer can sleep (EnergyPMSet).
t_BatteryRefresh_OBJC_FILES += ../../../Energy/EnergyPMSet.m
../../../Energy/EnergyPMSet.m_FILE_FLAGS += $(ARCFLAGS)
ifeq ($(LIDBACKEND_UNAME_S),Linux)
t_BatteryRefresh_OBJCFLAGS += $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
t_BatteryRefresh_TOOL_LIBS += -ldbus-1
endif

# CPUGovernorBackend.h/.m live in Energy/ (Libraries/CPUGovernorBackend
# packages the same source as libCPUGovernorBackend for Energy and the
# Battery extra); link the source directly here rather than the library so
# the test needs nothing installed.
t_CPUGovernorBackend_OBJC_FILES = t_CPUGovernorBackend.m ../../../Energy/CPUGovernorBackend.m
t_CPUGovernorBackend_OBJCFLAGS += -I../../../Energy
# It is built ARC in both real targets; match that here too.
../../../Energy/CPUGovernorBackend.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_WorldClockList_OBJC_FILES = t_WorldClockList.m ../../MenuExtras/ClockExtra/WorldClockList.m
t_WorldClockList_OBJCFLAGS += -I../../MenuExtras/ClockExtra
../../MenuExtras/ClockExtra/WorldClockList.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# The Clock extra's own -menu, so the test can replay the manager's build
# order against it: the extra (ARC, like the bundle) plus GSMenuExtraContext,
# which it calls back through.  GSMenuExtraContext.m and WorldClockList.m
# already carry the ARC flags with their targets above - the flags are keyed
# by the path - so only the extra itself needs them here.
t_ClockMenu_OBJC_FILES = t_ClockMenu.m \
	../../GSMenuExtraContext.m \
	../../MenuExtras/ClockExtra/ClockExtra.m \
	../../MenuExtras/ClockExtra/WorldClockList.m
t_ClockMenu_OBJCFLAGS += -I../../MenuExtras/ClockExtra
../../MenuExtras/ClockExtra/ClockExtra.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
t_ClockMenu_TOOL_LIBS += -lgnustep-gui

# WLANMenuListPolicy only needs the WLAN model (NetworkModels.m), not the
# nmcli/BSD backends, so link that one collaborator rather than the whole
# NetworkBackend library.
t_WLANMenuListPolicy_OBJC_FILES = t_WLANMenuListPolicy.m \
	../../MenuExtras/WLANExtra/WLANMenuListPolicy.m \
	../../../Network/NetworkModels.m
t_WLANMenuListPolicy_OBJCFLAGS += -I../../MenuExtras/WLANExtra -I../../../Network
t_WLANMenuListPolicy_TOOL_LIBS += -lgnustep-gui
# The WLAN extra itself (ARC, like the bundle), with a stand-in backend and
# stand-ins for the other classes it refers to in the test.
t_WLANExtraCommands_OBJC_FILES = t_WLANExtraCommands.m \
	../../MenuExtras/WLANExtra/WLANExtra.m \
	../../MenuExtras/WLANExtra/WLANMenuListPolicy.m \
	../../../Network/NetworkModels.m
t_WLANExtraCommands_OBJCFLAGS += -I../../MenuExtras/WLANExtra -I../../../Network
t_WLANExtraCommands_TOOL_LIBS += -lgnustep-gui -ldispatch
../../MenuExtras/WLANExtra/WLANExtra.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
# WLANMenuListPolicy is built ARC in its real target (the WLAN extra bundle);
# match that here. NetworkModels.m (the WLAN model) is MRC in its own
# library and stays that way - forcing ARC on it would conflict with its
# explicit -release calls.
../../MenuExtras/WLANExtra/WLANMenuListPolicy.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# DBusMenuLayout is Foundation-only and ARC in Menu; the test scripts its
# one D-Bus call, so nothing else of Menu is linked.
t_DBusMenuLayout_OBJC_FILES = t_DBusMenuLayout.m ../../DBusMenuLayout.m
# Where a GTK menu item is carried out, Foundation only.
t_GTKActionTarget_OBJC_FILES = t_GTKActionTarget.m ../../GTKActionTarget.m
../../GTKActionTarget.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
# The Quit Menu adds for programs without one.
t_MenuQuitPolicy_OBJC_FILES = t_MenuQuitPolicy.m ../../MenuQuitPolicy.m
t_MenuQuitPolicy_TOOL_LIBS += -lgnustep-gui
# The workspace application Log Out ends without a session supervisor.
t_MenuWorkspaceApplication_OBJC_FILES = t_MenuWorkspaceApplication.m ../../MenuWorkspaceApplication.m
../../MenuWorkspaceApplication.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
t_MenuProcessLiveness_OBJC_FILES = t_MenuProcessLiveness.m ../../MenuProcessLiveness.m
t_MenuDOWorker_OBJC_FILES = t_MenuDOWorker.m ../../MenuDOWorker.m
t_MenuClientPort_OBJC_FILES = t_MenuClientPort.m ../../GNUStepMenuActionHandler.m ../../MenuDOWorker.m
t_MenuClientPort_TOOL_LIBS += -lgnustep-gui
# Which extras are shown, and that a list from the command line is not saved.
t_MenuExtraEnabledPreference_OBJC_FILES = t_MenuExtraEnabledPreference.m ../../MenuExtraEnabledPreference.m
../../MenuExtraEnabledPreference.m_FILE_FLAGS += $(ARCFLAGS)
# Crash reports, from copies of the tool that crash.
t_CrashHandler_OBJC_FILES = t_CrashHandler.m ../../CrashHandler.m
../../CrashHandler.m_FILE_FLAGS += $(ARCFLAGS)
# backtrace() is in libexecinfo on the BSDs, in libc on Linux.
ifneq ($(filter FreeBSD NextBSD OpenBSD,$(shell uname -s)),)
t_CrashHandler_TOOL_LIBS += -L/usr/local/lib -lexecinfo
endif
# TERM and INT while Menu starts.
t_MenuTerminationSignals_OBJC_FILES = t_MenuTerminationSignals.m ../../MenuTerminationSignals.m
../../MenuTerminationSignals.m_FILE_FLAGS += $(ARCFLAGS)
../../MenuDOWorker.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
../../GNUStepMenuActionHandler.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
../../MenuQuitPolicy.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_MenuClientReach_OBJC_FILES = t_MenuClientReach.m ../../GNUStepMenuActionHandler.m ../../MenuDOWorker.m
../../GNUStepMenuActionHandler.m_FILE_FLAGS += $(ARCFLAGS)
t_MenuClientReach_TOOL_LIBS += -lgnustep-gui

t_MenuInfoSubmenu_OBJC_FILES = t_MenuInfoSubmenu.m ../../MenuInfoSubmenu.m ../../MenuQuitPolicy.m
t_MenuInfoSubmenu_TOOL_LIBS += -lgnustep-gui
../../MenuInfoSubmenu.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_MenuApplicationActivation_OBJC_FILES = t_MenuApplicationActivation.m ../../MenuApplicationActivation.m
t_MenuApplicationActivation_TOOL_LIBS += -lX11
../../MenuApplicationActivation.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_MenuInspector_OBJC_FILES = t_MenuInspector.m ../../MenuInspector.m
t_MenuInspector_TOOL_LIBS += -lgnustep-gui
../../MenuInspector.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_MenuBarStateMachine_OBJC_FILES = t_MenuBarStateMachine.m ../../MenuBarStateMachine.m
../../MenuBarStateMachine.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_MenuTransientOwner_OBJC_FILES = t_MenuTransientOwner.m ../../MenuTransientOwner.m
t_MenuTransientOwner_TOOL_LIBS += -lX11
../../MenuTransientOwner.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_MenuDesktopEntryNames_OBJC_FILES = t_MenuDesktopEntryNames.m ../../MenuDesktopEntryNames.m ../../MenuQuitPolicy.m
t_MenuDesktopEntryNames_TOOL_LIBS += -lgnustep-gui
../../MenuDesktopEntryNames.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# What About This Computer reads from the system.
t_AboutComputerInfo_OBJC_FILES = t_AboutComputerInfo.m ../../AboutComputerInfo.m
t_AboutComputerInfo_TOOL_LIBS += -lX11
../../AboutComputerInfo.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# About This Computer as Menu shows it.  Needs a display: skips without
# $DISPLAY, run under xvfb-run.
t_AboutComputerPanel_OBJC_FILES = t_AboutComputerPanel.m ../../AboutComputerPanel.m \
	../../AboutComputerInfo.m ../../MenuCloseKey.m
t_AboutComputerPanel_TOOL_LIBS += -lgnustep-gui -lX11
../../AboutComputerPanel.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
../../MenuCloseKey.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# What the Bluetooth extra shows for a reading of the stack, and how it
# reads it.  The device model comes from the Bluetooth pane's sources (MRC,
# as in libBluetoothBackend), so the test needs nothing installed.
t_BluetoothMenuState_OBJC_FILES = t_BluetoothMenuState.m \
	../../MenuExtras/BluetoothExtra/BluetoothMenuState.m \
	../../MenuExtras/BluetoothExtra/BluetoothMenuRefresher.m \
	../../../Bluetooth/BluetoothModels.m
t_BluetoothMenuState_OBJCFLAGS += -I../../MenuExtras/BluetoothExtra -I../../../Bluetooth
t_BluetoothMenuState_TOOL_LIBS += -ldispatch
../../MenuExtras/BluetoothExtra/BluetoothMenuState.m_FILE_FLAGS += $(ARCFLAGS)
../../MenuExtras/BluetoothExtra/BluetoothMenuRefresher.m_FILE_FLAGS += $(ARCFLAGS)

# Reading the Menu Items folder of the system menu.
t_MenuItemsFolder_OBJC_FILES = t_MenuItemsFolder.m ../../MenuItemsFolder.m
../../MenuItemsFolder.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# The parser of the shortcuts GTK and D-Bus menus give, which includes it.
t_ShortcutParsing_OBJC_FILES = t_ShortcutParsing.m
t_ShortcutParsing_TOOL_LIBS += -lgnustep-gui -lX11
# The parser asks gettext for GTK's key names; the BSDs keep it in libintl.
ifneq ($(filter FreeBSD NextBSD OpenBSD,$(LIDBACKEND_UNAME_S)),)
t_ShortcutParsing_TOOL_LIBS += -L/usr/local/lib -lintl
endif
# The menu item DBusMenuParser makes from a D-Bus menu layout item; the
# classes that would talk to the program are stand-ins in the test.
t_DBusMenuItemState_OBJC_FILES = t_DBusMenuItemState.m ../../DBusMenuParser.m \
	../../DBusMenuLayout.m ../../DBusMenuShortcutParser.m
t_DBusMenuItemState_TOOL_LIBS += -lgnustep-gui -lX11
ifneq ($(filter FreeBSD NextBSD OpenBSD,$(LIDBACKEND_UNAME_S)),)
t_DBusMenuItemState_TOOL_LIBS += -L/usr/local/lib -lintl
endif
../../DBusMenuParser.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
../../DBusMenuShortcutParser.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
# A program's submenus opened and closed in real menus (DISPLAY), with the
# swizzle that tells their delegates; the program is a stand-in in the test.
t_DBusSubmenuAboutToShow_OBJC_FILES = t_DBusSubmenuAboutToShow.m ../../DBusSubmenuManager.m \
	../../DBusMenuParser.m ../../DBusMenuLayout.m ../../DBusMenuShortcutParser.m \
	../../DBusMenuActionHandler.m ../../MenuQuitPolicy.m ../../MenuOpeningSwizzle.m \
	../../MenuShortcutItems.m
t_DBusSubmenuAboutToShow_TOOL_LIBS += -lgnustep-gui -lX11
ifneq ($(filter FreeBSD NextBSD OpenBSD,$(LIDBACKEND_UNAME_S)),)
t_DBusSubmenuAboutToShow_TOOL_LIBS += -L/usr/local/lib -lintl
endif
../../DBusMenuActionHandler.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
../../MenuOpeningSwizzle.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
../../MenuShortcutItems.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
../../DBusSubmenuManager.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
t_MenuContentsMatch_OBJC_FILES = t_MenuContentsMatch.m ../../MenuContentsMatch.m
t_MenuContentsMatch_TOOL_LIBS += -lgnustep-gui
../../DBusMenuLayout.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# EnergyLidCloseOnceArmer is Foundation-only and ships ARC (Libraries/
# EnergyBackend builds it that way); Testing.h is not ARC-safe, so link the
# unit as a separate object (per-file ARC flag below) rather than #include
# it into this test's own (non-ARC) translation unit.
t_LidCloseOnce_OBJC_FILES = t_LidCloseOnce.m ../../../Energy/EnergyLidCloseOnce.m
t_LidCloseOnce_OBJCFLAGS += -I../../../Energy
../../../Energy/EnergyLidCloseOnce.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# The "Stay awake at lid close" menu item's check mark, driven through the
# extra's real -menu/-validateMenuItem: with a fake armer injected via a
# TestHooks category - proves the UI reflects EnergyLidCloseOnceArmer's
# state, not just that the state machine itself is correct in isolation.
t_BatteryLidMenuItem_OBJC_FILES = t_BatteryLidMenuItem.m \
	../../GSMenuExtraContext.m \
	../../MenuExtras/BatteryExtra/BatteryExtra.m \
	../../../Energy/EnergyLidCloseOnce.m \
	../../../Energy/EnergyLidBackend.m
../../GSMenuExtraContext.m_FILE_FLAGS += $(ARCFLAGS)
../../MenuExtras/BatteryExtra/BatteryExtra.m_FILE_FLAGS += $(ARCFLAGS)
t_BatteryLidMenuItem_TOOL_LIBS += -lgnustep-gui
t_BatteryLidMenuItem_OBJC_FILES += ../../../Energy/CPUGovernorBackend.m
t_BatteryLidMenuItem_OBJC_FILES += ../../../Energy/EnergyPMSet.m
t_BatteryLidMenuItem_OBJCFLAGS += -I../../../Energy
t_BatteryLidMenuItem_TOOL_LIBS += -ldispatch
ifeq ($(LIDBACKEND_UNAME_S),Linux)
t_BatteryLidMenuItem_OBJCFLAGS += $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
t_BatteryLidMenuItem_TOOL_LIBS += -ldbus-1
endif

# MenuBarLayout is Foundation-only (no display needed): the pure geometry
# that decides which titles/extras a bar of a given width can show.
t_MenuBarLayout_OBJC_FILES = t_MenuBarLayout.m ../../MenuBarLayout.m

# The primary-monitor rule shared with gershwin-workspace, and the menu bar
# geometry built on it.  Foundation-only; PrimaryMonitor.m also holds the
# RandR query, so it links libX11 and libXrandr without opening a display.
t_PrimaryMonitor_OBJC_FILES = t_PrimaryMonitor.m ../../PrimaryMonitor.m
t_PrimaryMonitor_TOOL_LIBS += -lXrandr -lX11
t_PrimaryMonitorLive_OBJC_FILES = t_PrimaryMonitorLive.m ../../PrimaryMonitor.m
t_PrimaryMonitorLive_TOOL_LIBS += -lXrandr -lX11
t_MenuBarGeometry_OBJC_FILES = t_MenuBarGeometry.m ../../MenuBarGeometry.m \
	../../PrimaryMonitor.m
t_MenuBarGeometry_TOOL_LIBS += -lXrandr -lX11

# The right-hand end of the bar: the extras group, its anchor, and what an
# extra that comes and goes does to the room it takes.  Foundation-only -
# the geometry, with the widths the view adds on top of an extra's own.
t_ExtrasBarLayout_OBJC_FILES = t_ExtrasBarLayout.m

# The extras view lays every item out at the width its extra asked for, on
# the passes NSMenuView runs by itself too.  Needs a display (real fonts):
# skips without $DISPLAY, run under xvfb-run.
t_ExtrasMenuViewWidths_OBJC_FILES = t_ExtrasMenuViewWidths.m ../../GSExtrasMenuView.m \
	../../MenuBarGeometry.m ../../PrimaryMonitor.m
t_ExtrasMenuViewWidths_TOOL_LIBS += -lgnustep-gui -lXrandr -lX11
# Menu builds the view with ARC; the tool stays MRC for the PASS macros, so
# only the view's own object gets the ARC flags (keyed by its path as written).
../../GSExtrasMenuView.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# The media hub.  MPRISMediaController is the D-Bus half and is tested
# against a dbus-daemon and a real (fake) MPRIS2 player that
# t_MPRISMediaController.m starts for itself; t_MediaHub is the merge of the
# bus players with the native player over Distributed Objects, driven
# against a player standing in for Player.  Both link the controller's
# source rather than a library, so neither needs anything installed.
# MediaRemote is where the interface the hub serves, and the one the native
# player serves, are declared; libdispatch comes with the hub's poll queue,
# and libdbus with the controller.
t_MPRISMediaController_OBJC_FILES = t_MPRISMediaController.m ../../MPRISMediaController.m
../../MPRISMediaController.m_FILE_FLAGS += $(ARCFLAGS)
t_MPRISMediaController_OBJCFLAGS += -I../../../MediaRemote
t_MPRISMediaController_OBJCFLAGS += $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
t_MPRISMediaController_TOOL_LIBS += -ldbus-1

t_MediaHub_OBJC_FILES = t_MediaHub.m ../../MediaHub.m ../../MPRISMediaController.m
../../MediaHub.m_FILE_FLAGS += $(ARCFLAGS)
../../MPRISMediaController.m_FILE_FLAGS += $(ARCFLAGS)
t_MediaHub_OBJCFLAGS += -I../../../MediaRemote
t_MediaHub_OBJCFLAGS += $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
# MediaHub serves its connection in the menu tracking modes, which AppKit defines.
t_MediaHub_TOOL_LIBS += -ldbus-1 -ldispatch -lgnustep-gui

# The play, pause, stop, next and previous keys.  MediaKeyController steers
# the media hub, so the hub and its bus half are linked as for t_MediaHub;
# the sound and backlight factories are stand-ins in the test.
t_MediaKeyTransport_OBJC_FILES = t_MediaKeyTransport.m ../../MediaKeyController.m ../../MediaHub.m ../../MPRISMediaController.m
../../MediaKeyController.m_FILE_FLAGS += $(ARCFLAGS)
t_MediaKeyTransport_OBJCFLAGS += -I../../../MediaRemote -I../../../Sound -I../../../Network
t_MediaKeyTransport_OBJCFLAGS += $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
t_MediaKeyTransport_TOOL_LIBS += -ldbus-1 -ldispatch -lgnustep-gui -lX11
# Off Linux the controller also makes the network backend (BSDBackend),
# which the NetworkBackend library has.
ifneq ($(filter FreeBSD NextBSD OpenBSD,$(LIDBACKEND_UNAME_S)),)
t_MediaKeyTransport_TOOL_LIBS += -lNetworkBackend
endif

# The Sound and Brightness extras on the manager's tick, with stand-in
# backends and a stand-in JackSupervisor defined in the test.
t_ExtraTick_OBJC_FILES = t_ExtraTick.m ../../GSMenuExtraContext.m \
	../../MenuExtras/SoundExtra/SoundExtra.m ../../MenuExtras/BrightnessExtra/BrightnessExtra.m
../../MenuExtras/SoundExtra/SoundExtra.m_FILE_FLAGS += $(ARCFLAGS)
../../MenuExtras/BrightnessExtra/BrightnessExtra.m_FILE_FLAGS += $(ARCFLAGS)
t_ExtraTick_OBJCFLAGS += -I../../MenuExtras/SoundExtra -I../../MenuExtras/BrightnessExtra -I../../../Sound
t_ExtraTick_TOOL_LIBS += -lgnustep-gui -ldispatch

# The window scans in MenuUtils.m are ARC in Menu; the test tool itself stays
# non-ARC.  Needs an X display to do anything (it says so when there is none).
t_MenuUtilsWindows_OBJC_FILES = t_MenuUtilsWindows.m ../../MenuUtils.m ../../MenuProcessLiveness.m
../../MenuUtils.m_FILE_FLAGS += $(ARCFLAGS)
t_MenuUtilsWindows_TOOL_LIBS += -lX11 -ldispatch

# Which window gets the keyboard back after the search box; MenuUtils.m
# carries its ARC flags from t_MenuUtilsWindows above.
t_MenuFocusReturn_OBJC_FILES = t_MenuFocusReturn.m ../../MenuFocusReturn.m ../../MenuUtils.m ../../MenuProcessLiveness.m
../../MenuFocusReturn.m_FILE_FLAGS += $(ARCFLAGS)
t_MenuFocusReturn_TOOL_LIBS += -lX11 -ldispatch

# How Menu paces its looks at the D-Bus socket.
t_MenuDBusWakeups_OBJC_FILES = t_MenuDBusWakeups.m ../../MenuDBusWakeups.m
../../MenuDBusWakeups.m_FILE_FLAGS += $(ARCFLAGS)

# When the search box closes because the focus went elsewhere.
t_ActionSearchFocus_OBJC_FILES = t_ActionSearchFocus.m ../../ActionSearchFocus.m
../../ActionSearchFocus.m_FILE_FLAGS += $(ARCFLAGS)

# The search box: the query it reports while the user types; needs DISPLAY
# (the desktop theme's search field, as in Menu).
TEST_TOOL_NAME += t_ActionSearchBox
t_ActionSearchBox_OBJC_FILES = t_ActionSearchBox.m ../../ActionSearchBox.m
../../ActionSearchBox.m_FILE_FLAGS += $(ARCFLAGS)
t_ActionSearchBox_TOOL_LIBS += -lgnustep-gui -lX11

# What the search lists for a query and how the list is laid out; headless.
TEST_TOOL_NAME += t_ActionSearchRules
t_ActionSearchRules_OBJC_FILES = t_ActionSearchRules.m ../../ActionSearchRules.m
../../ActionSearchRules.m_FILE_FLAGS += $(ARCFLAGS)

# Starting programs from the bar and its search; headless.
TEST_TOOL_NAME += t_MenuLaunch
t_MenuLaunch_OBJC_FILES = t_MenuLaunch.m ../../MenuLaunch.m
../../MenuLaunch.m_FILE_FLAGS += $(ARCFLAGS)

# The menu bar's widget reaches every menu protocol handler.
t_MenuProtocolManager_OBJC_FILES = t_MenuProtocolManager.m ../../MenuProtocolManager.m ../../MenuInspector.m
../../MenuProtocolManager.m_FILE_FLAGS += $(ARCFLAGS)
t_MenuProtocolManager_TOOL_LIBS += -ldispatch -lgnustep-gui

# Windows Menu does not ask for menus again for a while.
t_MenuWindowMemory_OBJC_FILES = t_MenuWindowMemory.m ../../MenuWindowMemory.m
../../MenuWindowMemory.m_FILE_FLAGS += $(ARCFLAGS)

# How often pushed menus are applied.
t_MenuPushGate_OBJC_FILES = t_MenuPushGate.m ../../MenuPushGate.m ../../MenuProcessLiveness.m
t_MenuPushGate_TOOL_LIBS += -ldispatch
../../MenuPushGate.m_FILE_FLAGS += $(ARCFLAGS)

# The power key: a short press asks, holding it shuts down.
t_MenuPowerKey_OBJC_FILES = t_MenuPowerKey.m ../../MenuPowerKey.m
../../MenuPowerKey.m_FILE_FLAGS += $(ARCFLAGS)

# Which keys reach an open menu; the class beside it, which needs a display,
# is linked but not used, so this runs headless.
t_MenuTrackingKeyboard_OBJC_FILES = t_MenuTrackingKeyboard.m ../../MenuTrackingKeyboard.m
../../MenuTrackingKeyboard.m_FILE_FLAGS += $(ARCFLAGS)
t_MenuTrackingKeyboard_TOOL_LIBS += -lX11 -ldispatch -lgnustep-gui

# CaptivePortalDetector.m is plain (non-ARC) Objective-C over libcurl; link the
# source rather than the library so the test needs nothing installed.
t_CaptivePortalBlock_OBJC_FILES = t_CaptivePortalBlock.m ../../../Network/CaptivePortalDetector.m
t_CaptivePortalBlock_OBJCFLAGS += -I../../../Network $(shell pkg-config --cflags libcurl 2>/dev/null)
t_CaptivePortalBlock_TOOL_LIBS += $(shell pkg-config --libs libcurl 2>/dev/null || echo -lcurl) -ldispatch

# Same source, linked for the pure verdict and WISPr parsing tests.
t_CaptivePortalWISPr_OBJC_FILES = t_CaptivePortalWISPr.m ../../../Network/CaptivePortalDetector.m
t_CaptivePortalWISPr_OBJCFLAGS += -I../../../Network $(shell pkg-config --cflags libcurl 2>/dev/null)
t_CaptivePortalWISPr_TOOL_LIBS += $(shell pkg-config --libs libcurl 2>/dev/null || echo -lcurl) -ldispatch

# JackSupport is Foundation-only MRC and loads libjack at run time; the unit
# test needs no jackd, the live test starts its own on a private server name
# and skips when none is installed.
JACKSUPPORT_LIBS :=
ifeq ($(LIDBACKEND_UNAME_S),Linux)
JACKSUPPORT_LIBS := -ldl
endif
t_JackSupport_OBJC_FILES = t_JackSupport.m ../../../Sound/JackSupport.m
t_JackSupport_OBJCFLAGS += -I../../..
t_JackSupport_TOOL_LIBS += $(JACKSUPPORT_LIBS)
t_JackSupportLive_OBJC_FILES = t_JackSupportLive.m ../../../Sound/JackSupport.m
t_JackSupportLive_OBJCFLAGS += -I../../..
t_JackSupportLive_TOOL_LIBS += $(JACKSUPPORT_LIBS)

# JackSupervisor drives the JACK sources above; the unit test runs it in a
# fake world, the live test against a private jackd with the dummy driver.
t_JackSupervisor_OBJC_FILES = t_JackSupervisor.m ../../../Sound/JackSupervisor.m ../../../Sound/JackSupport.m
t_JackSupervisor_OBJCFLAGS += -I../../..
t_JackSupervisor_TOOL_LIBS += $(JACKSUPPORT_LIBS)
t_JackSupervisorLive_OBJC_FILES = t_JackSupervisorLive.m ../../../Sound/JackSupervisor.m ../../../Sound/JackSupport.m
t_JackSupervisorLive_OBJCFLAGS += -I../../..
t_JackSupervisorLive_TOOL_LIBS += $(JACKSUPPORT_LIBS)

# The Sound pane's JACK decisions; Foundation only.
t_SoundJackSettingsModel_OBJC_FILES = t_SoundJackSettingsModel.m \
	../../../Sound/SoundJackSettingsModel.m ../../../Sound/JackSupport.m
t_SoundJackSettingsModel_OBJCFLAGS += -I../../..
t_SoundJackSettingsModel_TOOL_LIBS += $(JACKSUPPORT_LIBS)

# The alert sound decisions of the Sound pane in JACK mode; Foundation only.
t_SoundJackAlertPolicy_OBJC_FILES = t_SoundJackAlertPolicy.m \
	../../../Sound/SoundJackAlertPolicy.m
t_SoundJackAlertPolicy_OBJCFLAGS += -I../../..

# The ALSA backend with the JACK support it must not destroy: built from the
# sources (not libSoundBackend) so the test needs nothing installed.
t_ALSABackendJack_OBJC_FILES = t_ALSABackendJack.m \
	../../../Sound/ALSABackend.m ../../../Sound/SoundModels.m ../../../Sound/WavScale.m \
	../../../Sound/JackSupport.m ../../../Sound/SoundJackSettingsModel.m \
	../../../Sound/SoundJackAlertPolicy.m
t_ALSABackendJack_C_FILES = ../../../Sound/SoundBalance.c
t_ALSABackendJack_OBJCFLAGS += -I../../..
t_ALSABackendJack_TOOL_LIBS += -lgnustep-gui -ldispatch $(JACKSUPPORT_LIBS)

t_MenuInstanceTakeover_OBJC_FILES = t_MenuInstanceTakeover.m ../../MenuInstanceTakeover.m \
	../../MenuXErrorTrap.m
../../MenuInstanceTakeover.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
t_MenuInstanceTakeover_TOOL_LIBS += -lX11

# Needs an X display to do anything (it says so when there is none).
t_MenuXErrorTrap_OBJC_FILES = t_MenuXErrorTrap.m ../../MenuXErrorTrap.m
../../MenuXErrorTrap.m_FILE_FLAGS += $(ARCFLAGS)
t_MenuXErrorTrap_TOOL_LIBS += -lX11

# Which keycodes a media key is grabbed on.  Needs an X display (it says
# so when there is none).
t_MenuKeycodes_OBJC_FILES = t_MenuKeycodes.m ../../MenuKeycodes.m
../../MenuKeycodes.m_FILE_FLAGS += $(ARCFLAGS)
t_MenuKeycodes_TOOL_LIBS += -lX11

t_MenuWindowWatchdog_OBJC_FILES = t_MenuWindowWatchdog.m ../../MenuWindowWatchdog.m

# The hog finder reads ProcessInfo records from the Processes application's
# shared sampler sources.  The units are ARC; the test tool is not.  Flags are
# keyed by the path exactly as listed.
t_ProcessHogMonitor_OBJC_FILES = t_ProcessHogMonitor.m ../../ProcessHogMonitor.m \
	../../../Processes/ProcessInfo.m ../../../Processes/ProcessHealth.m
t_ProcessHogMonitor_INCLUDE_DIRS += -I../../../Processes
../../ProcessHogMonitor.m_FILE_FLAGS += $(ARCFLAGS)
../../../Processes/ProcessInfo.m_FILE_FLAGS += -DGS_WITH_ARC=1 $(ARCFLAGS)
../../../Processes/ProcessHealth.m_FILE_FLAGS += -DGS_WITH_ARC=1 $(ARCFLAGS)

t_NotificationCenter_OBJC_FILES = t_NotificationCenter.m ../../MenuExtras/NotificationsExtra/NotificationCenter.m
t_NotificationCenter_OBJCFLAGS += -I../../MenuExtras/NotificationsExtra
../../MenuExtras/NotificationsExtra/NotificationCenter.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# The server's D-Bus side on a dbus-daemon the test starts for itself.
t_NotificationBus_OBJC_FILES = t_NotificationBus.m ../../MenuExtras/NotificationsExtra/NotificationBus.m \
	../../MenuExtras/NotificationsExtra/NotificationCenter.m
t_NotificationBus_OBJCFLAGS += -I../../MenuExtras/NotificationsExtra
t_NotificationBus_OBJCFLAGS += $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
t_NotificationBus_TOOL_LIBS += -ldbus-1 -lgnustep-gui
../../MenuExtras/NotificationsExtra/NotificationBus.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_NotificationText_OBJC_FILES = t_NotificationText.m ../../MenuExtras/NotificationsExtra/NotificationText.m
t_NotificationText_OBJCFLAGS += -I../../MenuExtras/NotificationsExtra
../../MenuExtras/NotificationsExtra/NotificationText.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_NotificationIcon_OBJC_FILES = t_NotificationIcon.m ../../MenuExtras/NotificationsExtra/NotificationIcon.m \
	../../MenuExtras/NotificationsExtra/NotificationCenter.m
t_NotificationIcon_OBJCFLAGS += -I../../MenuExtras/NotificationsExtra
t_NotificationIcon_TOOL_LIBS += -lgnustep-gui
../../MenuExtras/NotificationsExtra/NotificationIcon.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_NotificationStackLayout_OBJC_FILES = t_NotificationStackLayout.m ../../MenuExtras/NotificationsExtra/NotificationStackLayout.m
t_NotificationStackLayout_OBJCFLAGS += -I../../MenuExtras/NotificationsExtra
../../MenuExtras/NotificationsExtra/NotificationStackLayout.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_NotificationShape_OBJC_FILES = t_NotificationShape.m ../../MenuExtras/NotificationsExtra/NotificationShape.m
t_NotificationShape_OBJCFLAGS += -I../../MenuExtras/NotificationsExtra
t_NotificationShape_TOOL_LIBS += -lgnustep-gui -lX11
../../MenuExtras/NotificationsExtra/NotificationShape.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# The bar's background repaints whole whatever asks.  Needs a display:
# skips without $DISPLAY, run under xvfb-run.
t_MenuBarBackground_OBJC_FILES = t_MenuBarBackground.m ../../CustomMenuPanel.m
t_MenuBarBackground_TOOL_LIBS += -lgnustep-gui
../../CustomMenuPanel.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# The bar's titles and clock draw only their items, no background of their
# own.  Needs a display: skips without $DISPLAY.
t_MenuBarItemsDrawing_OBJC_FILES = t_MenuBarItemsDrawing.m ../../MenuBarItemsDrawing.m
t_MenuBarItemsDrawing_TOOL_LIBS += -lgnustep-gui
../../MenuBarItemsDrawing.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# RAMUsedKB is a header-only C function, so the test needs nothing else.
t_RAMUsage_OBJC_FILES = t_RAMUsage.m
t_RAMUsage_OBJCFLAGS += -I../../MenuExtras/RAMExtra

include $(GNUSTEP_MAKEFILES)/test-tool.make

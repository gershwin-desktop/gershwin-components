include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_ShortcutReregistration t_CPUGovernorBackend t_WorldClockList t_WLANMenuListPolicy t_DBusMenuLayout t_MenuContentsMatch t_LidCloseOnce t_MenuBarLayout t_MPRISMediaController t_MediaHub t_MenuUtilsWindows t_MenuFocusReturn t_MenuTrackingKeyboard t_CaptivePortalBlock t_CaptivePortalWISPr t_JackSupport t_JackSupportLive t_SoundJackSettingsModel t_ALSABackendJack t_SoundJackAlertPolicy t_JackSupervisor t_JackSupervisorLive t_MenuInstanceTakeover t_MenuXErrorTrap t_MenuWindowWatchdog t_ProcessHogMonitor t_PrimaryMonitor t_PrimaryMonitorLive t_MenuBarGeometry t_NotificationCenter t_NotificationBus t_NotificationText t_NotificationIcon t_NotificationStackLayout t_NotificationShape t_ShortcutParsing t_GTKActionTarget t_MenuQuitPolicy t_MenuInfoSubmenu t_MenuApplicationActivation t_MenuTransientOwner t_MenuBarStateMachine t_MenuDBusWakeups t_ActionSearchFocus t_MenuProtocolManager t_MenuWindowMemory t_MenuPushGate t_MenuPowerKey t_MenuDesktopEntryNames t_MenuItemsFolder t_AboutComputerInfo t_AboutComputerPanel t_BluetoothMenuState t_MenuBarBackground t_MenuBarItemsDrawing t_RAMUsage t_MenuInspector t_MenuProcessLiveness t_MenuDOWorker t_DBusMenuItemState t_CrashHandler t_MenuTerminationSignals t_MenuKeycodes t_MediaKeyTransport t_DBusSubmenuAboutToShow t_StatusItemsBar t_MenuClientPort t_MenuClientReach

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I../..
# Testing.h releases its own objects, so the tests are built without ARC.
ADDITIONAL_OBJCFLAGS += -fobjc-runtime=gnustep-2.0 -Wno-unused-parameter
ADDITIONAL_INCLUDE_DIRS += -I../..
# GUI tools start in the plain theme (GSTestPlainTheme.h says why)
ADDITIONAL_INCLUDE_DIRS += -I../../../Tests

# The system the tools are built on, for what only some systems link.
LIDBACKEND_UNAME_S := $(shell uname -s)

t_ShortcutReregistration_OBJC_FILES = t_ShortcutReregistration.m

# Per-file flags are keyed by the path exactly as listed, or they are
# silently ignored.
ARCFLAGS = -fobjc-arc -fobjc-arc-exceptions

# CPUGovernorBackend.h/.m live in Energy/ (Libraries/CPUGovernorBackend
# packages the same source as libCPUGovernorBackend for Energy and the
# Battery status item); link the source directly here rather than the library so
# the test needs nothing installed.
t_CPUGovernorBackend_OBJC_FILES = t_CPUGovernorBackend.m ../../../Energy/CPUGovernorBackend.m
t_CPUGovernorBackend_OBJCFLAGS += -I../../../Energy
# It is built ARC in both real targets; match that here too.
../../../Energy/CPUGovernorBackend.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# The Clock status item's list of world clocks.
SI = ../../../rewrite/Menu/StatusItems
t_WorldClockList_OBJC_FILES = t_WorldClockList.m $(SI)/Clock/WorldClockList.m
t_WorldClockList_OBJCFLAGS += -I$(SI)/Clock
$(SI)/Clock/WorldClockList.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# WLANMenuListPolicy only needs the WLAN model (NetworkModels.m), not the
# nmcli/BSD backends, so link that one collaborator rather than the whole
# NetworkBackend library.
t_WLANMenuListPolicy_OBJC_FILES = t_WLANMenuListPolicy.m \
	$(SI)/WLAN/WLANMenuListPolicy.m \
	../../../Network/NetworkModels.m
t_WLANMenuListPolicy_OBJCFLAGS += -I$(SI)/WLAN -I../../../Network
t_WLANMenuListPolicy_TOOL_LIBS += -lgnustep-gui
# WLANMenuListPolicy is built ARC in its real target (the WLAN status item);
# match that here. NetworkModels.m (the WLAN model) is MRC in its own
# library and stays that way - forcing ARC on it would conflict with its
# explicit -release calls.
$(SI)/WLAN/WLANMenuListPolicy.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# DBusMenuLayout is Foundation-only and ARC in Menu; the test scripts its
# one D-Bus call, so nothing else of Menu is linked.
t_DBusMenuLayout_OBJC_FILES = t_DBusMenuLayout.m ../../DBusMenuLayout.m
# Where a GTK menu item is carried out, Foundation only.
t_GTKActionTarget_OBJC_FILES = t_GTKActionTarget.m ../../GTKActionTarget.m
../../GTKActionTarget.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
# The Quit Menu adds for programs without one.
t_MenuQuitPolicy_OBJC_FILES = t_MenuQuitPolicy.m ../../MenuQuitPolicy.m
t_MenuQuitPolicy_TOOL_LIBS += -lgnustep-gui
t_MenuProcessLiveness_OBJC_FILES = t_MenuProcessLiveness.m ../../MenuProcessLiveness.m
t_MenuDOWorker_OBJC_FILES = t_MenuDOWorker.m ../../MenuDOWorker.m
t_MenuClientPort_OBJC_FILES = t_MenuClientPort.m ../../GNUStepMenuActionHandler.m ../../MenuDOWorker.m
t_MenuClientPort_TOOL_LIBS += -lgnustep-gui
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

# What the Bluetooth status item shows for a reading of the stack, and how it
# reads it.  The device model comes from the Bluetooth pane's sources (MRC,
# as in libBluetoothBackend), so the test needs nothing installed.
t_BluetoothMenuState_OBJC_FILES = t_BluetoothMenuState.m \
	$(SI)/Bluetooth/BluetoothMenuState.m \
	$(SI)/Bluetooth/BluetoothMenuRefresher.m \
	../../../Bluetooth/BluetoothModels.m
t_BluetoothMenuState_OBJCFLAGS += -I$(SI)/Bluetooth -I../../../Bluetooth
t_BluetoothMenuState_TOOL_LIBS += -ldispatch
$(SI)/Bluetooth/BluetoothMenuState.m_FILE_FLAGS += $(ARCFLAGS)
$(SI)/Bluetooth/BluetoothMenuRefresher.m_FILE_FLAGS += $(ARCFLAGS)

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

t_NotificationCenter_OBJC_FILES = t_NotificationCenter.m $(SI)/Notifications/NotificationCenter.m
t_NotificationCenter_OBJCFLAGS += -I$(SI)/Notifications
$(SI)/Notifications/NotificationCenter.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# The server's D-Bus side on a dbus-daemon the test starts for itself.
t_NotificationBus_OBJC_FILES = t_NotificationBus.m $(SI)/Notifications/NotificationBus.m \
	$(SI)/Notifications/NotificationCenter.m
t_NotificationBus_OBJCFLAGS += -I$(SI)/Notifications
t_NotificationBus_OBJCFLAGS += $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
t_NotificationBus_TOOL_LIBS += -ldbus-1 -lgnustep-gui
$(SI)/Notifications/NotificationBus.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_NotificationText_OBJC_FILES = t_NotificationText.m $(SI)/Notifications/NotificationText.m
t_NotificationText_OBJCFLAGS += -I$(SI)/Notifications
$(SI)/Notifications/NotificationText.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_NotificationIcon_OBJC_FILES = t_NotificationIcon.m $(SI)/Notifications/NotificationIcon.m \
	$(SI)/Notifications/NotificationCenter.m
t_NotificationIcon_OBJCFLAGS += -I$(SI)/Notifications
t_NotificationIcon_TOOL_LIBS += -lgnustep-gui
$(SI)/Notifications/NotificationIcon.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_NotificationStackLayout_OBJC_FILES = t_NotificationStackLayout.m $(SI)/Notifications/NotificationStackLayout.m
t_NotificationStackLayout_OBJCFLAGS += -I$(SI)/Notifications
$(SI)/Notifications/NotificationStackLayout.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_NotificationShape_OBJC_FILES = t_NotificationShape.m $(SI)/Notifications/NotificationShape.m
t_NotificationShape_OBJCFLAGS += -I$(SI)/Notifications
t_NotificationShape_TOOL_LIBS += -lgnustep-gui -lX11
$(SI)/Notifications/NotificationShape.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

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
t_RAMUsage_OBJCFLAGS += -I$(SI)/RAM

# The status items on the old Menu's bar: MenuStatusItemsBar with the host
# MenuNext shows them with (compiled from the rewrite, as Menu does) over
# libStatusBar, the library built in this tree when there is one.  Needs a
# display: skips without $DISPLAY.
REWRITE = ../../../rewrite/Menu/Sources
STATUSBAR = $(CURDIR)/../../../Libraries/StatusBar
t_StatusItemsBar_OBJC_FILES = t_StatusItemsBar.m ../../MenuStatusItemsBar.m \
	$(REWRITE)/StatusItems/MBStatusItemsHost.m $(REWRITE)/StatusItems/MBStatusItemsLayout.m \
	$(REWRITE)/BarUI/MBBarMenuView.m $(REWRITE)/BarUI/MBMenuIcon.m $(REWRITE)/Model/MBMenuNode.m \
	../../MenuBarLayout.m ../../MenuBarGeometry.m ../../PrimaryMonitor.m
t_StatusItemsBar_INCLUDE_DIRS += -I$(REWRITE)/StatusItems -I$(REWRITE)/BarUI -I$(REWRITE)/Model \
	-I$(STATUSBAR)
t_StatusItemsBar_LIB_DIRS += -L$(STATUSBAR)/obj
t_StatusItemsBar_TOOL_LIBS += -lStatusBar -lgnustep-gui -lXrandr -lX11
# -L here too: gnustep-make puts the domains' folders ahead of the tool's.
t_StatusItemsBar_LDFLAGS += -L$(STATUSBAR)/obj -Wl,-rpath,$(STATUSBAR)/obj
../../MenuStatusItemsBar.m_FILE_FLAGS += $(ARCFLAGS)
$(REWRITE)/StatusItems/MBStatusItemsHost.m_FILE_FLAGS += $(ARCFLAGS)
$(REWRITE)/StatusItems/MBStatusItemsLayout.m_FILE_FLAGS += $(ARCFLAGS)
$(REWRITE)/BarUI/MBBarMenuView.m_FILE_FLAGS += $(ARCFLAGS)
$(REWRITE)/BarUI/MBMenuIcon.m_FILE_FLAGS += $(ARCFLAGS)
$(REWRITE)/Model/MBMenuNode.m_FILE_FLAGS += $(ARCFLAGS)

include $(GNUSTEP_MAKEFILES)/test-tool.make

# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# MenuNext's unit tests (ObjectTesting).  Hand-written: run `gmake`, then
# each ./obj/t_*; never gnustep-tests here, which would replace this file.
# The live tests (t_FocusWindows, t_XErrorTrap) start a private Xvfb
# themselves.

ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := /System/Library/Makefiles
endif
# Build with gmake -j1 (Tests/ci-build.sh does): the tools compile the
# same sources from outside this directory, whose objects land in one
# shared subdirectory (obj/t_X.obj/../../Sources), so tools built at once
# race on it.
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_BarState t_AppNames t_FocusWindows t_XErrorTrap \
	t_NormalizeMenu t_MenuNode t_DOThread t_NativeSource t_BarSplit

SRC = ../../Sources
OLD = ../../../../Menu
ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I$(SRC)/Model -I$(SRC)/Core -I$(SRC)/X -I$(SRC)/Native -I$(SRC)/BarUI -I$(OLD)
# Testing.h releases its own objects, so the tests are built without ARC;
# the sources under test are ARC, as in MenuNext.
ADDITIONAL_OBJCFLAGS += -fobjc-runtime=gnustep-2.0 -Wall -Wextra -Wno-unused-parameter
ARCFLAGS = -fobjc-arc -fobjc-arc-exceptions

t_BarState_OBJC_FILES = t_BarState.m $(SRC)/Core/MBBarState.m
$(SRC)/Core/MBBarState.m_FILE_FLAGS += $(ARCFLAGS)

t_BarSplit_OBJC_FILES = t_BarSplit.m $(SRC)/BarUI/MBBarSplit.m

# The bar's background, one piece across its width (Q095).  Needs a
# display: uses DISPLAY, else starts a private Xvfb.
TEST_TOOL_NAME += t_BarBackground
$(SRC)/BarUI/MBBarWindow.m_FILE_FLAGS += $(ARCFLAGS)
t_BarBackground_OBJC_FILES = t_BarBackground.m $(SRC)/BarUI/MBBarWindow.m \
	$(SRC)/BarUI/MBBarMenuView.m $(SRC)/BarUI/MBMenuIcon.m $(SRC)/Model/MBMenuNode.m \
	$(OLD)/MenuBarGeometry.m $(OLD)/PrimaryMonitor.m
t_BarBackground_TOOL_LIBS += -lgnustep-gui -lX11 -lXrandr

# What reads the properties of windows, and which process they name.
FOCUS = $(SRC)/X/MBXFocus.m $(OLD)/MenuProcessLiveness.m

t_AppNames_OBJC_FILES = t_AppNames.m $(SRC)/Core/MBAppNames.m \
	$(OLD)/MenuQuitPolicy.m $(OLD)/MenuDesktopEntryNames.m
$(SRC)/Core/MBAppNames.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/MenuQuitPolicy.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/MenuDesktopEntryNames.m_FILE_FLAGS += $(ARCFLAGS)
t_AppNames_TOOL_LIBS += -lgnustep-gui

t_FocusWindows_OBJC_FILES = t_FocusWindows.m $(FOCUS) $(SRC)/X/MBXThread.m \
	$(SRC)/X/MBXErrorTrap.m
$(SRC)/X/MBXFocus.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/X/MBXThread.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/X/MBXErrorTrap.m_FILE_FLAGS += $(ARCFLAGS)
t_FocusWindows_TOOL_LIBS += -lX11

t_XErrorTrap_OBJC_FILES = t_XErrorTrap.m $(SRC)/X/MBXErrorTrap.m
t_XErrorTrap_TOOL_LIBS += -lX11

# The menu model and the native source (S3).
$(SRC)/Model/MBMenuNode.m_FILE_FLAGS += $(ARCFLAGS)

t_NormalizeMenu_OBJC_FILES = t_NormalizeMenu.m $(SRC)/Model/MBNormalizeMenu.m \
	$(SRC)/Model/MBMenuNode.m $(OLD)/MenuQuitPolicy.m
$(SRC)/Model/MBNormalizeMenu.m_FILE_FLAGS += $(ARCFLAGS)
t_NormalizeMenu_TOOL_LIBS += -lgnustep-gui

t_MenuNode_OBJC_FILES = t_MenuNode.m $(SRC)/Model/MBMenuNode.m \
	$(SRC)/Native/MBNativeSource.m $(SRC)/Native/MBDOThread.m $(SRC)/BarUI/MBBarMenuView.m \
	$(SRC)/BarUI/MBMenuIcon.m \
	$(OLD)/MenuBarGeometry.m $(OLD)/PrimaryMonitor.m $(OLD)/MenuPushGate.m \
	$(OLD)/MenuProcessLiveness.m
$(SRC)/Native/MBNativeSource.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/Native/MBDOThread.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/BarUI/MBBarMenuView.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/BarUI/MBMenuIcon.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/BarUI/MBMenuKeyboard.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/MenuBarGeometry.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/PrimaryMonitor.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/MenuPushGate.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/MenuProcessLiveness.m_FILE_FLAGS += $(ARCFLAGS)
t_MenuNode_TOOL_LIBS += -lgnustep-gui -lX11 -lXrandr -ldispatch

t_DOThread_OBJC_FILES = t_DOThread.m $(SRC)/Native/MBDOThread.m

t_NativeSource_OBJC_FILES = t_NativeSource.m $(SRC)/Native/MBNativeSource.m \
	$(SRC)/Native/MBDOThread.m $(SRC)/Model/MBMenuNode.m $(OLD)/MenuPushGate.m \
	$(OLD)/MenuProcessLiveness.m
# The old MenuPushGate.m checks held pushes on a dispatch queue.
t_NativeSource_TOOL_LIBS += -ldispatch

# About This Computer, Force Quit and the system commands (S8).  The panels'
# tests start a private Xvfb.
TEST_TOOL_NAME += t_SystemCommands t_PowerKeyDevice t_AboutPanel t_ForceQuitPanel
PROC = ../../../../Processes
ADDITIONAL_INCLUDE_DIRS += -I$(SRC)/System -I$(SRC)/Quit -I$(PROC) -I../../../../Tests

t_SystemCommands_OBJC_FILES = t_SystemCommands.m $(SRC)/System/MBSystemCommands.m \
	$(OLD)/MenuPowerKey.m
$(SRC)/System/MBSystemCommands.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/MenuPowerKey.m_FILE_FLAGS += $(ARCFLAGS)

t_PowerKeyDevice_OBJC_FILES = t_PowerKeyDevice.m $(SRC)/System/MBPowerKeyDevice.m
$(SRC)/System/MBPowerKeyDevice.m_FILE_FLAGS += $(ARCFLAGS)

t_AboutPanel_OBJC_FILES = t_AboutPanel.m $(SRC)/System/MBAboutPanel.m \
	$(OLD)/AboutComputerInfo.m $(OLD)/MenuCloseKey.m
$(SRC)/System/MBAboutPanel.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/AboutComputerInfo.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/MenuCloseKey.m_FILE_FLAGS += $(ARCFLAGS)
t_AboutPanel_TOOL_LIBS += -lgnustep-gui -lX11

# The Processes sources spell ARC as GS_WITH_ARC, as in the old Menu.
t_ForceQuitPanel_OBJC_FILES = t_ForceQuitPanel.m $(SRC)/Quit/MBForceQuitPanel.m \
	$(SRC)/Quit/MBRunningApplications.m $(FOCUS) $(OLD)/ProcessHogMonitor.m \
	$(OLD)/MenuCloseKey.m $(PROC)/ProcessSampler.m $(PROC)/ProcessInfo.m $(PROC)/ProcessHealth.m
$(SRC)/Quit/MBForceQuitPanel.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/Quit/MBRunningApplications.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/ProcessHogMonitor.m_FILE_FLAGS += $(ARCFLAGS)
$(PROC)/ProcessSampler.m_FILE_FLAGS += $(ARCFLAGS) -DGS_WITH_ARC=1
$(PROC)/ProcessInfo.m_FILE_FLAGS += $(ARCFLAGS) -DGS_WITH_ARC=1
$(PROC)/ProcessHealth.m_FILE_FLAGS += $(ARCFLAGS) -DGS_WITH_ARC=1
t_ForceQuitPanel_TOOL_LIBS += -lgnustep-gui -lX11

# Dropdowns, keyboard and shortcuts (S4).  t_DropdownBuild, t_XGrabs and
# a part of t_MenuFocusReturn start a private Xvfb.
TEST_TOOL_NAME += t_ShortcutSet t_MenuTrackingKeyboard t_MenuFocusReturn t_DropdownBuild t_XGrabs
GRABS = $(SRC)/X/MBXGrabs.m $(SRC)/Core/MBShortcutSet.m $(SRC)/Model/MBMenuNode.m \
	$(SRC)/X/MBXErrorTrap.m $(FOCUS)
$(SRC)/Core/MBShortcutSet.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/X/MBXGrabs.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/X/MBXFocusReturn.m_FILE_FLAGS += $(ARCFLAGS)

t_ShortcutSet_OBJC_FILES = t_ShortcutSet.m $(SRC)/Core/MBShortcutSet.m $(SRC)/Model/MBMenuNode.m
t_ShortcutSet_TOOL_LIBS += -lX11

t_MenuTrackingKeyboard_OBJC_FILES = t_MenuTrackingKeyboard.m $(GRABS)
t_MenuTrackingKeyboard_TOOL_LIBS += -lX11

t_MenuFocusReturn_OBJC_FILES = t_MenuFocusReturn.m $(SRC)/X/MBXFocusReturn.m $(FOCUS)
t_MenuFocusReturn_TOOL_LIBS += -lX11

t_DropdownBuild_OBJC_FILES = t_DropdownBuild.m $(SRC)/BarUI/MBBarMenuView.m \
	$(SRC)/BarUI/MBMenuIcon.m \
	$(SRC)/Model/MBMenuNode.m $(OLD)/MenuBarGeometry.m $(OLD)/PrimaryMonitor.m
t_DropdownBuild_TOOL_LIBS += -lgnustep-gui -lX11 -lXrandr

t_XGrabs_OBJC_FILES = t_XGrabs.m $(GRABS)
t_XGrabs_TOOL_LIBS += -lX11 -lXtst

# The pictures of the system menu's entries and the Menu Items folder
# (Q073, Q443, Q444).  t_SystemMenuIcons starts a private Xvfb.
TEST_TOOL_NAME += t_MenuSizedIcon t_MenuItemsFolder t_SystemMenuIcons
$(SRC)/System/MBSystemMenu.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/MenuItemsFolder.m_FILE_FLAGS += $(ARCFLAGS)

t_MenuSizedIcon_OBJC_FILES = t_MenuSizedIcon.m $(SRC)/BarUI/MBMenuIcon.m
t_MenuSizedIcon_TOOL_LIBS += -lgnustep-gui

t_MenuItemsFolder_OBJC_FILES = t_MenuItemsFolder.m $(OLD)/MenuItemsFolder.m

t_SystemMenuIcons_OBJC_FILES = t_SystemMenuIcons.m $(SRC)/System/MBSystemMenu.m \
	$(SRC)/System/MBSystemCommands.m $(SRC)/BarUI/MBBarMenuView.m $(SRC)/BarUI/MBMenuIcon.m \
	$(SRC)/BarUI/MBMenuKeyboard.m \
	$(SRC)/Model/MBMenuNode.m $(OLD)/MenuItemsFolder.m $(OLD)/MenuPowerKey.m \
	$(OLD)/MenuBarGeometry.m $(OLD)/PrimaryMonitor.m
t_SystemMenuIcons_TOOL_LIBS += -lgnustep-gui -lX11 -lXrandr

# D-Bus and the DBusMenu source (S5).  t_DBusMenuSource starts a private
# dbus-daemon and Xvfb and runs ../Clients/obj/dbusmenu-client (built
# there with gmake when missing).
TEST_TOOL_NAME += t_DBusShortcut t_DBusMenuLayout t_DBusRegistry t_DBusMenuSource
DBUS_CFLAGS := $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
ADDITIONAL_INCLUDE_DIRS += -I$(SRC)/DBus
ADDITIONAL_CPPFLAGS += $(DBUS_CFLAGS)
INTL_LIBS =
ifeq ($(findstring BSD,$(shell uname -s)),BSD)
INTL_LIBS = -L/usr/local/lib -lintl
endif
$(SRC)/DBus/MBDBus.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/DBus/MBDBusShortcut.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/DBus/MBDBusMenuLayout.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/DBus/MBDBusRegistry.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/DBus/MBDBusMenuSource.m_FILE_FLAGS += $(ARCFLAGS)

t_DBusShortcut_OBJC_FILES = t_DBusShortcut.m $(SRC)/DBus/MBDBusShortcut.m
t_DBusShortcut_TOOL_LIBS += -lX11 $(INTL_LIBS)

t_DBusMenuLayout_OBJC_FILES = t_DBusMenuLayout.m $(SRC)/DBus/MBDBusMenuLayout.m \
	$(SRC)/DBus/MBDBusShortcut.m $(SRC)/Model/MBMenuNode.m
t_DBusMenuLayout_TOOL_LIBS += -lX11 $(INTL_LIBS)

t_DBusRegistry_OBJC_FILES = t_DBusRegistry.m $(SRC)/DBus/MBDBusRegistry.m

t_DBusMenuSource_OBJC_FILES = t_DBusMenuSource.m $(SRC)/DBus/MBDBus.m \
	$(SRC)/DBus/MBDBusMenuSource.m $(SRC)/DBus/MBDBusMenuLayout.m \
	$(SRC)/DBus/MBDBusShortcut.m $(SRC)/DBus/MBDBusRegistry.m $(SRC)/Model/MBMenuNode.m \
	$(SRC)/Model/MBNormalizeMenu.m $(OLD)/MenuQuitPolicy.m
t_DBusMenuSource_TOOL_LIBS += -lgnustep-gui -ldbus-1 -lX11 $(INTL_LIBS)

# The GMenu source, against menus the test exports itself.
TEST_TOOL_NAME += t_GMenuModel t_GMenuSource
$(SRC)/DBus/MBGMenuModel.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/DBus/MBGMenuSource.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/GTKActionTarget.m_FILE_FLAGS += $(ARCFLAGS)
GMODEL = $(SRC)/DBus/MBGMenuModel.m $(OLD)/GTKActionTarget.m $(SRC)/DBus/MBDBusMenuLayout.m \
	$(SRC)/DBus/MBDBusShortcut.m $(SRC)/Model/MBMenuNode.m
t_GMenuModel_OBJC_FILES = t_GMenuModel.m $(GMODEL)
t_GMenuModel_TOOL_LIBS += -lX11 $(INTL_LIBS)
t_GMenuSource_OBJC_FILES = t_GMenuSource.m $(GMODEL) $(SRC)/DBus/MBGMenuSource.m \
	$(SRC)/DBus/MBDBus.m $(SRC)/DBus/MBDBusMenuSource.m $(SRC)/DBus/MBDBusRegistry.m
t_GMenuSource_TOOL_LIBS += -lgnustep-gui -ldbus-1 -lX11 $(INTL_LIBS)

# Menu policies and Quit (S6).  t_QuitAction starts a private Xvfb.
TEST_TOOL_NAME += t_QuitAction
$(SRC)/Quit/MBQuitAction.m_FILE_FLAGS += $(ARCFLAGS)

t_QuitAction_OBJC_FILES = t_QuitAction.m $(SRC)/Quit/MBQuitAction.m $(FOCUS) \
	$(SRC)/X/MBXErrorTrap.m $(OLD)/MenuQuitPolicy.m
t_QuitAction_TOOL_LIBS += -lgnustep-gui -lX11

# The search (S7).  t_SearchPanel starts a private Xvfb.
TEST_TOOL_NAME += t_SearchIndex t_SearchPanel
ADDITIONAL_INCLUDE_DIRS += -I$(SRC)/Search
$(SRC)/Search/MBSearchIndex.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/Search/MBSearchPanel.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/ActionSearchFocus.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/MenuApplicationActivation.m_FILE_FLAGS += $(ARCFLAGS)

t_SearchIndex_OBJC_FILES = t_SearchIndex.m $(SRC)/Search/MBSearchIndex.m \
	$(SRC)/Model/MBMenuNode.m $(OLD)/MenuDesktopEntryNames.m $(OLD)/MenuQuitPolicy.m

t_SearchPanel_OBJC_FILES = t_SearchPanel.m $(SRC)/Search/MBSearchPanel.m \
	$(SRC)/Search/MBSearchIndex.m $(SRC)/Model/MBMenuNode.m $(FOCUS) \
	$(SRC)/X/MBXFocusReturn.m $(OLD)/ActionSearchFocus.m $(OLD)/MenuApplicationActivation.m \
	$(OLD)/MenuDesktopEntryNames.m $(OLD)/MenuQuitPolicy.m
t_SearchPanel_TOOL_LIBS += -lgnustep-gui -lX11

# Media (S9).  t_MediaHub starts a private dbus-daemon and runs
# ../Clients/obj/mpris-client and native-player (built there with gmake
# when missing).
TEST_TOOL_NAME += t_MediaKeys t_MediaHub
ADDITIONAL_INCLUDE_DIRS += -I$(SRC)/Media -I../../../../MediaRemote \
	-I/System/Library/Headers/SoundBackend -I/System/Library/Headers/NetworkBackend
$(SRC)/Media/MBMediaKeys.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/Media/MBMPRIS.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/Media/MBMediaHub.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/BacklightBackend.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/SysfsBacklightBackend.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/FreeBSDBacklightBackend.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/WsconsBacklightBackend.m_FILE_FLAGS += $(ARCFLAGS)

t_MediaKeys_OBJC_FILES = t_MediaKeys.m $(SRC)/Media/MBMediaKeys.m $(OLD)/BacklightBackend.m \
	$(OLD)/SysfsBacklightBackend.m $(OLD)/FreeBSDBacklightBackend.m \
	$(OLD)/WsconsBacklightBackend.m
t_MediaKeys_TOOL_LIBS += -lSoundBackend -lNetworkBackend -lgnustep-gui

t_MediaHub_OBJC_FILES = t_MediaHub.m $(SRC)/Media/MBMediaHub.m $(SRC)/Media/MBMPRIS.m \
	$(SRC)/DBus/MBDBus.m $(SRC)/Native/MBDOThread.m
t_MediaHub_TOOL_LIBS += -lgnustep-gui -ldbus-1

# Takeover, crash handler, start and exit (S10).  The tools run copies
# of themselves; t_Takeover starts a private Xvfb.
TEST_TOOL_NAME += t_Takeover t_CrashHandler t_Lifecycle
$(SRC)/System/MBTakeover.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/System/MBCrashHandler.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/System/MBLifecycle.m_FILE_FLAGS += $(ARCFLAGS)

t_Takeover_OBJC_FILES = t_Takeover.m $(SRC)/System/MBTakeover.m
t_Takeover_TOOL_LIBS += -lX11

t_CrashHandler_OBJC_FILES = t_CrashHandler.m $(SRC)/System/MBCrashHandler.m
ifneq ($(filter FreeBSD NextBSD OpenBSD,$(shell uname -s)),)
t_CrashHandler_TOOL_LIBS += -L/usr/local/lib -lexecinfo
endif

t_Lifecycle_OBJC_FILES = t_Lifecycle.m $(SRC)/System/MBLifecycle.m $(SRC)/System/MBTakeover.m \
	$(SRC)/X/MBXThread.m $(FOCUS) $(SRC)/X/MBXErrorTrap.m
t_Lifecycle_TOOL_LIBS += -lgnustep-gui -lX11

# Status items (S11).  t_StatusItemsHost starts a private Xvfb and loads
# the Clock bundle built in ../../StatusItems/Clock (gmake in rewrite/Menu
# first); both link the status bar library built in this tree.
TEST_TOOL_NAME += t_StatusItemsLayout t_StatusItemsHost
STATUSBAR = $(CURDIR)/../../../../Libraries/StatusBar
$(SRC)/StatusItems/MBStatusItemsLayout.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/StatusItems/MBStatusItemsHost.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/MenuBarLayout.m_FILE_FLAGS += $(ARCFLAGS)

t_StatusItemsLayout_OBJC_FILES = t_StatusItemsLayout.m $(SRC)/StatusItems/MBStatusItemsLayout.m \
	$(OLD)/MenuBarLayout.m
t_StatusItemsLayout_INCLUDE_DIRS += -I$(SRC)/StatusItems

t_StatusItemsHost_OBJC_FILES = t_StatusItemsHost.m $(SRC)/StatusItems/MBStatusItemsHost.m \
	$(SRC)/StatusItems/MBStatusItemsLayout.m $(OLD)/MenuBarLayout.m \
	$(SRC)/BarUI/MBBarMenuView.m $(SRC)/BarUI/MBMenuIcon.m $(SRC)/Model/MBMenuNode.m \
	$(OLD)/MenuBarGeometry.m \
	$(OLD)/PrimaryMonitor.m
t_StatusItemsHost_INCLUDE_DIRS += -I$(SRC)/StatusItems -I$(STATUSBAR)
t_StatusItemsHost_LIB_DIRS += -L$(STATUSBAR)/obj
t_StatusItemsHost_TOOL_LIBS += -lStatusBar -lgnustep-gui -lX11 -lXrandr
# -L here too: gnustep-make puts the domains' folders ahead of the tool's,
# and an installed older library would be linked.
t_StatusItemsHost_LDFLAGS += -L$(STATUSBAR)/obj -Wl,--disable-new-dtags -Wl,-rpath,$(STATUSBAR)/obj

# The freedesktop tray (Phase 6, PLAN "Status items" part 5).  t_Tray's
# live sets start a private dbus-daemon (SKIP without one) and run
# ../Clients/obj/tray-client (built there with gmake when missing); they
# need DISPLAY, else they start a private Xvfb.  libdbus through
# pkg-config, which knows /usr/local on the BSDs.
TEST_TOOL_NAME += t_Tray
DBUS_LIBS := $(shell pkg-config --libs dbus-1 2>/dev/null || echo "-ldbus-1")
$(SRC)/StatusItems/MBTrayModel.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/StatusItems/MBTrayHost.m_FILE_FLAGS += $(ARCFLAGS)
t_Tray_OBJC_FILES = t_Tray.m $(SRC)/StatusItems/MBTrayModel.m $(SRC)/StatusItems/MBTrayHost.m \
	$(SRC)/DBus/MBDBus.m $(SRC)/DBus/MBDBusMenuLayout.m $(SRC)/DBus/MBDBusShortcut.m \
	$(SRC)/BarUI/MBBarMenuView.m $(SRC)/BarUI/MBMenuIcon.m $(SRC)/Model/MBMenuNode.m \
	$(OLD)/MenuBarGeometry.m \
	$(OLD)/PrimaryMonitor.m
t_Tray_INCLUDE_DIRS += -I$(SRC)/StatusItems -I$(STATUSBAR)
t_Tray_LIB_DIRS += -L$(STATUSBAR)/obj
t_Tray_TOOL_LIBS += -lStatusBar -lgnustep-gui $(DBUS_LIBS) -lX11 -lXrandr $(INTL_LIBS)
t_Tray_LDFLAGS += -L$(STATUSBAR)/obj -Wl,--disable-new-dtags -Wl,-rpath,$(STATUSBAR)/obj

# The X system tray (XEmbed): pure rules, then a client docking on a
# private Xvfb it starts itself.
TEST_TOOL_NAME += t_XEmbedTray
$(SRC)/StatusItems/MBXEmbedTrayModel.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/StatusItems/MBXEmbedTray.m_FILE_FLAGS += $(ARCFLAGS)
t_XEmbedTray_OBJC_FILES = t_XEmbedTray.m $(SRC)/StatusItems/MBXEmbedTrayModel.m \
	$(SRC)/StatusItems/MBXEmbedTray.m
t_XEmbedTray_INCLUDE_DIRS += -I$(SRC)/StatusItems -I$(STATUSBAR)
t_XEmbedTray_LIB_DIRS += -L$(STATUSBAR)/obj
t_XEmbedTray_TOOL_LIBS += -lStatusBar -lgnustep-gui -lX11
t_XEmbedTray_LDFLAGS += -L$(STATUSBAR)/obj -Wl,--disable-new-dtags -Wl,-rpath,$(STATUSBAR)/obj

# The status items of S13: each loads its bundle built in
# ../../StatusItems/<Name> (gmake in rewrite/Menu first) on a private Xvfb;
# t_MediaStatusItem runs it on the media hub with ../Clients' mpris-client
# and t_NotificationsStatusItem drives the server with gdbus, each on a
# private dbus-daemon.  They link the status bar library built in this
# tree.
TEST_TOOL_NAME += t_WLANStatusItem t_MediaStatusItem t_NotificationsStatusItem \
	t_BuildMonitorStatusItem
S13_TOOLS = t_WLANStatusItem t_MediaStatusItem t_NotificationsStatusItem t_BuildMonitorStatusItem
$(foreach t,$(S13_TOOLS),$(eval $(t)_INCLUDE_DIRS += -I$(STATUSBAR)))
$(foreach t,$(S13_TOOLS),$(eval $(t)_LIB_DIRS += -L$(STATUSBAR)/obj))
$(foreach t,$(S13_TOOLS),$(eval $(t)_TOOL_LIBS += -lStatusBar -lgnustep-gui -lX11))
$(foreach t,$(S13_TOOLS),$(eval $(t)_LDFLAGS += -Wl,--disable-new-dtags -Wl,-rpath,$(STATUSBAR)/obj))
t_WLANStatusItem_OBJC_FILES = t_WLANStatusItem.m
t_WLANStatusItem_INCLUDE_DIRS += -I../../../../Network
t_WLANStatusItem_TOOL_LIBS += -lNetworkBackend
t_MediaStatusItem_OBJC_FILES = t_MediaStatusItem.m $(SRC)/Media/MBMediaHub.m $(SRC)/Media/MBMPRIS.m \
	$(SRC)/DBus/MBDBus.m $(SRC)/Native/MBDOThread.m
t_MediaStatusItem_TOOL_LIBS += -ldbus-1
t_NotificationsStatusItem_OBJC_FILES = t_NotificationsStatusItem.m
t_BuildMonitorStatusItem_OBJC_FILES = t_BuildMonitorStatusItem.m \
	../../StatusItems/BuildMonitor/BuildMonitorRuns.m
../../StatusItems/BuildMonitor/BuildMonitorRuns.m_FILE_FLAGS += $(ARCFLAGS)
t_BuildMonitorStatusItem_INCLUDE_DIRS += -I../../StatusItems/BuildMonitor

# The built-in status items of S12 and their base, against stand-ins;
# t_StatusItems starts a private Xvfb and reads the bundles built in
# ../../StatusItems (gmake in rewrite/Menu first).  Every item file finds
# its strings as in a bundle, and its icons in the built bundles
# (BuiltStatusItemImage in the test).
# The old Menu's tests of the files the items share with it (RAMUsage.h,
# the Bluetooth menu state) run here too, against the same sources.
TEST_TOOL_NAME += t_StatusItems t_RAMUsage t_BluetoothMenuState t_CPUGovernorBackend
ITEMS = ../../StatusItems
ITEMFLAGS = $(ARCFLAGS) -include $(ITEMS)/Shared/StatusItemStrings.h \
	-DStatusItemImage=BuiltStatusItemImage
t_StatusItems_OBJC_FILES = t_StatusItems.m $(ITEMS)/Shared/StatusItemRefresh.m \
	$(ITEMS)/CPU/CPUStatusItem.m $(ITEMS)/RAM/RAMStatusItem.m \
	$(ITEMS)/Battery/BatteryStatusItem.m $(ITEMS)/Brightness/BrightnessStatusItem.m \
	$(ITEMS)/Keyboard/KeyboardStatusItem.m $(ITEMS)/Sound/SoundStatusItem.m \
	$(ITEMS)/Bluetooth/BluetoothStatusItem.m $(ITEMS)/Bluetooth/BluetoothMenuState.m \
	$(ITEMS)/Bluetooth/BluetoothMenuRefresher.m
$(ITEMS)/Shared/StatusItemRefresh.m_FILE_FLAGS += $(ARCFLAGS) \
	-include $(ITEMS)/Shared/StatusItemStrings.h
$(ITEMS)/CPU/CPUStatusItem.m_FILE_FLAGS += $(ITEMFLAGS)
$(ITEMS)/RAM/RAMStatusItem.m_FILE_FLAGS += $(ITEMFLAGS)
$(ITEMS)/Battery/BatteryStatusItem.m_FILE_FLAGS += $(ITEMFLAGS)
$(ITEMS)/Brightness/BrightnessStatusItem.m_FILE_FLAGS += $(ITEMFLAGS)
$(ITEMS)/Keyboard/KeyboardStatusItem.m_FILE_FLAGS += $(ITEMFLAGS)
$(ITEMS)/Sound/SoundStatusItem.m_FILE_FLAGS += $(ITEMFLAGS)
$(ITEMS)/Bluetooth/BluetoothStatusItem.m_FILE_FLAGS += $(ITEMFLAGS)
# Shared with t_BluetoothMenuState below, so as the old Menu's test
# builds them; in a tool the item's strings and the program's are one.
$(ITEMS)/Bluetooth/BluetoothMenuState.m_FILE_FLAGS += $(ARCFLAGS)
$(ITEMS)/Bluetooth/BluetoothMenuRefresher.m_FILE_FLAGS += $(ARCFLAGS)
# The bundles' strings, so the tool (the items' bundle here) speaks German
# as they do.
t_StatusItems_HAS_RESOURCE_BUNDLE = yes
t_StatusItems_RESOURCE_FILES = $(ITEMS)/Shared/English.lproj $(ITEMS)/Shared/German.lproj \
	$(ITEMS)/Shared/Japanese.lproj
t_StatusItems_INCLUDE_DIRS += -I$(ITEMS)/Shared -I$(STATUSBAR) -I$(ITEMS)/RAM \
	-I$(ITEMS)/Bluetooth -I../../../../Energy -I../../../../Keyboard \
	-I../../../../Sound -I../../../../Bluetooth -I/System/Library/Headers/CPUGovernorBackend \
	-I/System/Library/Headers/EnergyBackend -I/System/Library/Headers/KeyboardBackend \
	-I/System/Library/Headers/SoundBackend -I/System/Library/Headers/BluetoothBackend
BACKLIGHT = $(CURDIR)/../../../../Libraries/BacklightBackend
t_StatusItems_LIB_DIRS += -L$(STATUSBAR)/obj -L$(BACKLIGHT)/obj
t_StatusItems_TOOL_LIBS += -lStatusBar -lBacklightBackend -lCPUGovernorBackend -lEnergyBackend \
	-lKeyboardBackend -lSoundBackend -lBluetoothBackend -ldispatch -lgnustep-gui -lX11
t_StatusItems_LDFLAGS += -Wl,--disable-new-dtags -Wl,-rpath,$(STATUSBAR)/obj \
	-Wl,-rpath,$(BACKLIGHT)/obj

OLDTESTS = $(OLD)/Tests/Unit
t_RAMUsage_OBJC_FILES = $(OLDTESTS)/t_RAMUsage.m
t_RAMUsage_INCLUDE_DIRS += -I$(ITEMS)/RAM
t_BluetoothMenuState_OBJC_FILES = $(OLDTESTS)/t_BluetoothMenuState.m \
	$(ITEMS)/Bluetooth/BluetoothMenuState.m $(ITEMS)/Bluetooth/BluetoothMenuRefresher.m
t_BluetoothMenuState_INCLUDE_DIRS += -I$(ITEMS)/Bluetooth -I../../../../Bluetooth
t_BluetoothMenuState_TOOL_LIBS += -lBluetoothBackend -ldispatch
t_CPUGovernorBackend_OBJC_FILES = $(OLDTESTS)/t_CPUGovernorBackend.m
t_CPUGovernorBackend_INCLUDE_DIRS += -I/System/Library/Headers/CPUGovernorBackend
t_CPUGovernorBackend_TOOL_LIBS += -lCPUGovernorBackend

include $(GNUSTEP_MAKEFILES)/test-tool.make

# The objects of the sources outside this directory land beside obj/,
# under their relative paths (obj/t_X.obj/../../Sources is ./Sources,
# $(OLD) and $(PROC) are rewrite/Menu/Menu and rewrite/Menu/Processes),
# where gnustep-make's clean does not look, so a clean build would reuse
# them.  Such a directory goes only while it holds nothing but objects and
# their dependency files.
OUTSIDE_OBJECT_DIRS = Sources StatusItems ../../Menu ../../Processes
after-clean::
	@for d in $(OUTSIDE_OBJECT_DIRS); do \
		if [ -d "$$d" ] && [ -z "$$(find "$$d" -type f ! -name '*.o' ! -name '*.d')" ]; then \
			rm -rf "$$d"; \
		fi; \
	done

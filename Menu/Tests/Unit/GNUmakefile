# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Menu's unit tests (ObjectTesting).  Hand-written: run `gmake`, then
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
COMMON = $(SRC)/Common
ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I$(SRC)/Model -I$(SRC)/Core -I$(SRC)/X -I$(SRC)/Native -I$(SRC)/BarUI -I$(COMMON)
# Testing.h releases its own objects, so the tests are built without ARC;
# the sources under test are ARC, as in Menu.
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
	$(COMMON)/MenuBarGeometry.m $(COMMON)/PrimaryMonitor.m
t_BarBackground_TOOL_LIBS += -lgnustep-gui -lX11 -lXrandr

# What reads the properties of windows, and which process they name.
FOCUS = $(SRC)/X/MBXFocus.m $(COMMON)/MenuProcessLiveness.m

t_AppNames_OBJC_FILES = t_AppNames.m $(SRC)/Core/MBAppNames.m \
	$(COMMON)/MenuQuitPolicy.m $(COMMON)/MenuDesktopEntryNames.m
$(SRC)/Core/MBAppNames.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/MenuQuitPolicy.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/MenuDesktopEntryNames.m_FILE_FLAGS += $(ARCFLAGS)
t_AppNames_TOOL_LIBS += -lgnustep-gui

t_FocusWindows_OBJC_FILES = t_FocusWindows.m $(FOCUS) $(SRC)/X/MBXThread.m \
	$(SRC)/X/MBXErrorTrap.m
$(SRC)/X/MBXFocus.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/X/MBXThread.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/X/MBXErrorTrap.m_FILE_FLAGS += $(ARCFLAGS)
t_FocusWindows_TOOL_LIBS += -lX11

t_XErrorTrap_OBJC_FILES = t_XErrorTrap.m $(SRC)/X/MBXErrorTrap.m
t_XErrorTrap_TOOL_LIBS += -lX11

# The menu model and the native source.
$(SRC)/Model/MBMenuNode.m_FILE_FLAGS += $(ARCFLAGS)

t_NormalizeMenu_OBJC_FILES = t_NormalizeMenu.m $(SRC)/Model/MBNormalizeMenu.m \
	$(SRC)/Model/MBMenuNode.m $(COMMON)/MenuQuitPolicy.m
$(SRC)/Model/MBNormalizeMenu.m_FILE_FLAGS += $(ARCFLAGS)
t_NormalizeMenu_TOOL_LIBS += -lgnustep-gui

t_MenuNode_OBJC_FILES = t_MenuNode.m $(SRC)/Model/MBMenuNode.m \
	$(SRC)/Native/MBNativeSource.m $(SRC)/Native/MBDOThread.m $(SRC)/BarUI/MBBarMenuView.m \
	$(SRC)/BarUI/MBMenuIcon.m \
	$(COMMON)/MenuBarGeometry.m $(COMMON)/PrimaryMonitor.m $(COMMON)/MenuPushGate.m \
	$(COMMON)/MenuProcessLiveness.m
$(SRC)/Native/MBNativeSource.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/Native/MBDOThread.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/BarUI/MBBarMenuView.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/BarUI/MBMenuIcon.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/BarUI/MBMenuKeyboard.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/MenuBarGeometry.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/PrimaryMonitor.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/MenuPushGate.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/MenuProcessLiveness.m_FILE_FLAGS += $(ARCFLAGS)
t_MenuNode_TOOL_LIBS += -lgnustep-gui -lX11 -lXrandr -ldispatch

t_DOThread_OBJC_FILES = t_DOThread.m $(SRC)/Native/MBDOThread.m

t_NativeSource_OBJC_FILES = t_NativeSource.m $(SRC)/Native/MBNativeSource.m \
	$(SRC)/Native/MBDOThread.m $(SRC)/Model/MBMenuNode.m $(COMMON)/MenuPushGate.m \
	$(COMMON)/MenuProcessLiveness.m
# MenuPushGate.m checks held pushes on a dispatch queue.
t_NativeSource_TOOL_LIBS += -ldispatch

# About This Computer, Force Quit and the system commands.  The panels'
# tests start a private Xvfb.
TEST_TOOL_NAME += t_SystemCommands t_PowerKeyDevice t_AboutPanel t_ForceQuitPanel
PROC = ../../../Processes
ADDITIONAL_INCLUDE_DIRS += -I$(SRC)/System -I$(SRC)/Quit -I$(PROC) -I../../../Tests

t_SystemCommands_OBJC_FILES = t_SystemCommands.m $(SRC)/System/MBSystemCommands.m \
	$(COMMON)/MenuPowerKey.m
$(SRC)/System/MBSystemCommands.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/MenuPowerKey.m_FILE_FLAGS += $(ARCFLAGS)

# Folders and pages opened through the workspace application, against a
# stand-in service under a name of the test's own.
TEST_TOOL_NAME += t_WorkspaceOpen
t_WorkspaceOpen_OBJC_FILES = t_WorkspaceOpen.m $(SRC)/System/MBWorkspaceOpen.m
$(SRC)/System/MBWorkspaceOpen.m_FILE_FLAGS += $(ARCFLAGS)
t_WorkspaceOpen_TOOL_LIBS += -lgnustep-gui -ldispatch

t_PowerKeyDevice_OBJC_FILES = t_PowerKeyDevice.m $(SRC)/System/MBPowerKeyDevice.m
$(SRC)/System/MBPowerKeyDevice.m_FILE_FLAGS += $(ARCFLAGS)

t_AboutPanel_OBJC_FILES = t_AboutPanel.m $(SRC)/System/MBAboutPanel.m \
	$(COMMON)/AboutComputerInfo.m $(COMMON)/MenuCloseKey.m
$(SRC)/System/MBAboutPanel.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/AboutComputerInfo.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/MenuCloseKey.m_FILE_FLAGS += $(ARCFLAGS)
t_AboutPanel_TOOL_LIBS += -lgnustep-gui -lX11

# The Processes sources spell ARC as GS_WITH_ARC, as in Menu's build.
t_ForceQuitPanel_OBJC_FILES = t_ForceQuitPanel.m $(SRC)/Quit/MBForceQuitPanel.m \
	$(SRC)/Quit/MBRunningApplications.m $(FOCUS) $(COMMON)/ProcessHogMonitor.m \
	$(COMMON)/MenuCloseKey.m $(PROC)/ProcessSampler.m $(PROC)/ProcessInfo.m $(PROC)/ProcessHealth.m
$(SRC)/Quit/MBForceQuitPanel.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/Quit/MBRunningApplications.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/ProcessHogMonitor.m_FILE_FLAGS += $(ARCFLAGS)
$(PROC)/ProcessSampler.m_FILE_FLAGS += $(ARCFLAGS) -DGS_WITH_ARC=1
$(PROC)/ProcessInfo.m_FILE_FLAGS += $(ARCFLAGS) -DGS_WITH_ARC=1
$(PROC)/ProcessHealth.m_FILE_FLAGS += $(ARCFLAGS) -DGS_WITH_ARC=1
t_ForceQuitPanel_TOOL_LIBS += -lgnustep-gui -lX11

# Dropdowns, keyboard and shortcuts.  t_DropdownBuild, t_XGrabs and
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
	$(SRC)/Model/MBMenuNode.m $(COMMON)/MenuBarGeometry.m $(COMMON)/PrimaryMonitor.m
t_DropdownBuild_TOOL_LIBS += -lgnustep-gui -lX11 -lXrandr

t_XGrabs_OBJC_FILES = t_XGrabs.m $(GRABS)
t_XGrabs_TOOL_LIBS += -lX11 -lXtst

# The pictures of the system menu's entries and the Menu Items folder
# (Q073, Q443, Q444).  t_SystemMenuIcons starts a private Xvfb.
TEST_TOOL_NAME += t_MenuSizedIcon t_MenuItemsFolder t_SystemMenuIcons
$(SRC)/System/MBSystemMenu.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/MenuItemsFolder.m_FILE_FLAGS += $(ARCFLAGS)

t_MenuSizedIcon_OBJC_FILES = t_MenuSizedIcon.m $(SRC)/BarUI/MBMenuIcon.m
t_MenuSizedIcon_TOOL_LIBS += -lgnustep-gui

t_MenuItemsFolder_OBJC_FILES = t_MenuItemsFolder.m $(COMMON)/MenuItemsFolder.m

t_SystemMenuIcons_OBJC_FILES = t_SystemMenuIcons.m $(SRC)/System/MBSystemMenu.m \
	$(SRC)/System/MBSystemCommands.m $(SRC)/BarUI/MBBarMenuView.m $(SRC)/BarUI/MBMenuIcon.m \
	$(SRC)/BarUI/MBMenuKeyboard.m \
	$(SRC)/Model/MBMenuNode.m $(COMMON)/MenuItemsFolder.m $(COMMON)/MenuPowerKey.m \
	$(COMMON)/MenuBarGeometry.m $(COMMON)/PrimaryMonitor.m
t_SystemMenuIcons_TOOL_LIBS += -lgnustep-gui -lX11 -lXrandr

# D-Bus and the DBusMenu source.  t_DBusMenuSource starts a private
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
# NextBSD has no libintl unless one was installed; MBDBusShortcut.m then
# builds without it.
ifeq ($(shell uname -s),NextBSD)
ifeq ($(wildcard /usr/include/libintl.h /usr/local/include/libintl.h),)
INTL_LIBS =
endif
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
	$(SRC)/DBus/MBDBusShortcut.m $(SRC)/DBus/MBDBusRegistry.m $(SRC)/Model/MBMenuNode.m
t_DBusMenuSource_TOOL_LIBS += -lgnustep-gui -ldbus-1 -lX11 $(INTL_LIBS)

# The GMenu source, against menus the test exports itself.
TEST_TOOL_NAME += t_GMenuModel t_GMenuSource
$(SRC)/DBus/MBGMenuModel.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/DBus/MBGMenuSource.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/GTKActionTarget.m_FILE_FLAGS += $(ARCFLAGS)
GMODEL = $(SRC)/DBus/MBGMenuModel.m $(COMMON)/GTKActionTarget.m $(SRC)/DBus/MBDBusMenuLayout.m \
	$(SRC)/DBus/MBDBusShortcut.m $(SRC)/Model/MBMenuNode.m
t_GMenuModel_OBJC_FILES = t_GMenuModel.m $(GMODEL)
t_GMenuModel_TOOL_LIBS += -lX11 $(INTL_LIBS)
t_GMenuSource_OBJC_FILES = t_GMenuSource.m $(GMODEL) $(SRC)/DBus/MBGMenuSource.m \
	$(SRC)/DBus/MBDBus.m $(SRC)/DBus/MBDBusMenuSource.m $(SRC)/DBus/MBDBusRegistry.m
t_GMenuSource_TOOL_LIBS += -lgnustep-gui -ldbus-1 -lX11 $(INTL_LIBS)

# Menu policies and Quit.  t_QuitAction starts a private Xvfb.
TEST_TOOL_NAME += t_QuitAction
$(SRC)/Quit/MBQuitAction.m_FILE_FLAGS += $(ARCFLAGS)

t_QuitAction_OBJC_FILES = t_QuitAction.m $(SRC)/Quit/MBQuitAction.m $(FOCUS) \
	$(SRC)/X/MBXErrorTrap.m $(COMMON)/MenuQuitPolicy.m
t_QuitAction_TOOL_LIBS += -lgnustep-gui -lX11

# The search.  t_SearchPanel starts a private Xvfb.
TEST_TOOL_NAME += t_SearchIndex t_SearchPanel
ADDITIONAL_INCLUDE_DIRS += -I$(SRC)/Search
$(SRC)/Search/MBSearchIndex.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/Search/MBSearchPanel.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/ActionSearchFocus.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/MenuApplicationActivation.m_FILE_FLAGS += $(ARCFLAGS)

t_SearchIndex_OBJC_FILES = t_SearchIndex.m $(SRC)/Search/MBSearchIndex.m \
	$(SRC)/Model/MBMenuNode.m $(COMMON)/MenuDesktopEntryNames.m $(COMMON)/MenuQuitPolicy.m

t_SearchPanel_OBJC_FILES = t_SearchPanel.m $(SRC)/Search/MBSearchPanel.m \
	$(SRC)/Search/MBSearchIndex.m $(SRC)/Model/MBMenuNode.m $(FOCUS) \
	$(SRC)/X/MBXFocusReturn.m $(COMMON)/ActionSearchFocus.m $(COMMON)/MenuApplicationActivation.m \
	$(COMMON)/MenuDesktopEntryNames.m $(COMMON)/MenuQuitPolicy.m
t_SearchPanel_TOOL_LIBS += -lgnustep-gui -lX11

# Media.  t_MediaHub starts a private dbus-daemon and runs
# ../Clients/obj/mpris-client and native-player (built there with gmake
# when missing).
TEST_TOOL_NAME += t_MediaKeys t_MediaHub
ADDITIONAL_INCLUDE_DIRS += -I$(SRC)/Media -I../../../MediaRemote \
	-I/System/Library/Headers/SoundBackend -I/System/Library/Headers/NetworkBackend
$(SRC)/Media/MBMediaKeys.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/Media/MBMPRIS.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/Media/MBMediaHub.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/BacklightBackend.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/SysfsBacklightBackend.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/FreeBSDBacklightBackend.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/WsconsBacklightBackend.m_FILE_FLAGS += $(ARCFLAGS)

t_MediaKeys_OBJC_FILES = t_MediaKeys.m $(SRC)/Media/MBMediaKeys.m $(COMMON)/BacklightBackend.m \
	$(COMMON)/SysfsBacklightBackend.m $(COMMON)/FreeBSDBacklightBackend.m \
	$(COMMON)/WsconsBacklightBackend.m
t_MediaKeys_TOOL_LIBS += -lSoundBackend -lNetworkBackend -lgnustep-gui

t_MediaHub_OBJC_FILES = t_MediaHub.m $(SRC)/Media/MBMediaHub.m $(SRC)/Media/MBMPRIS.m \
	$(SRC)/DBus/MBDBus.m $(SRC)/Native/MBDOThread.m
t_MediaHub_TOOL_LIBS += -lgnustep-gui -ldbus-1

# Takeover, crash handler, start and exit.  The tools run copies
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

# The status items host.  t_StatusItemsHost starts a private Xvfb and loads
# the Clock bundle built in ../../StatusItems/Clock (gmake in Menu
# first); both link the status bar library built in this tree.
TEST_TOOL_NAME += t_StatusItemsLayout t_StatusItemsHost
STATUSBAR = $(CURDIR)/../../../Libraries/StatusBar
$(SRC)/StatusItems/MBStatusItemsLayout.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/StatusItems/MBStatusItemsHost.m_FILE_FLAGS += $(ARCFLAGS)
$(COMMON)/MenuBarLayout.m_FILE_FLAGS += $(ARCFLAGS)

t_StatusItemsLayout_OBJC_FILES = t_StatusItemsLayout.m $(SRC)/StatusItems/MBStatusItemsLayout.m \
	$(COMMON)/MenuBarLayout.m
t_StatusItemsLayout_INCLUDE_DIRS += -I$(SRC)/StatusItems

t_StatusItemsHost_OBJC_FILES = t_StatusItemsHost.m $(SRC)/StatusItems/MBStatusItemsHost.m \
	$(SRC)/StatusItems/MBStatusItemsLayout.m $(COMMON)/MenuBarLayout.m \
	$(SRC)/BarUI/MBBarMenuView.m $(SRC)/BarUI/MBMenuIcon.m $(SRC)/Model/MBMenuNode.m \
	$(COMMON)/MenuBarGeometry.m \
	$(COMMON)/PrimaryMonitor.m
t_StatusItemsHost_INCLUDE_DIRS += -I$(SRC)/StatusItems -I$(STATUSBAR)
t_StatusItemsHost_LIB_DIRS += -L$(STATUSBAR)/obj
t_StatusItemsHost_TOOL_LIBS += -lStatusBar -lgnustep-gui -lX11 -lXrandr
# -L here too: gnustep-make puts the domains' folders ahead of the tool's,
# and an installed older library would be linked.
t_StatusItemsHost_LDFLAGS += -L$(STATUSBAR)/obj -Wl,--disable-new-dtags -Wl,-rpath,$(STATUSBAR)/obj

# The freedesktop tray (STATUS-ITEMS.md).  t_Tray's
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
	$(COMMON)/MenuBarGeometry.m \
	$(COMMON)/PrimaryMonitor.m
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

# The status items that talk to other programs (WLAN, Media,
# Notifications, Build Monitor): each loads its bundle built in
# ../../StatusItems/<Name> (gmake in Menu first) on a private Xvfb;
# t_MediaStatusItem runs it on the media hub with ../Clients' mpris-client
# and t_NotificationsStatusItem drives the server with gdbus, each on a
# private dbus-daemon.  They link the status bar library built in this
# tree.
TEST_TOOL_NAME += t_WLANStatusItem t_MediaStatusItem t_NotificationsStatusItem \
	t_BuildMonitorStatusItem
PEER_ITEM_TOOLS = t_WLANStatusItem t_MediaStatusItem t_NotificationsStatusItem t_BuildMonitorStatusItem
$(foreach t,$(PEER_ITEM_TOOLS),$(eval $(t)_INCLUDE_DIRS += -I$(STATUSBAR)))
$(foreach t,$(PEER_ITEM_TOOLS),$(eval $(t)_LIB_DIRS += -L$(STATUSBAR)/obj))
$(foreach t,$(PEER_ITEM_TOOLS),$(eval $(t)_TOOL_LIBS += -lStatusBar -lgnustep-gui -lX11))
$(foreach t,$(PEER_ITEM_TOOLS),$(eval $(t)_LDFLAGS += -Wl,--disable-new-dtags -Wl,-rpath,$(STATUSBAR)/obj))
t_WLANStatusItem_OBJC_FILES = t_WLANStatusItem.m
t_WLANStatusItem_INCLUDE_DIRS += -I../../../Network
t_WLANStatusItem_TOOL_LIBS += -lNetworkBackend
t_MediaStatusItem_OBJC_FILES = t_MediaStatusItem.m $(SRC)/Media/MBMediaHub.m $(SRC)/Media/MBMPRIS.m \
	$(SRC)/DBus/MBDBus.m $(SRC)/Native/MBDOThread.m
t_MediaStatusItem_TOOL_LIBS += -ldbus-1
t_NotificationsStatusItem_OBJC_FILES = t_NotificationsStatusItem.m
t_BuildMonitorStatusItem_OBJC_FILES = t_BuildMonitorStatusItem.m \
	../../StatusItems/BuildMonitor/BuildMonitorRuns.m
../../StatusItems/BuildMonitor/BuildMonitorRuns.m_FILE_FLAGS += $(ARCFLAGS)
t_BuildMonitorStatusItem_INCLUDE_DIRS += -I../../StatusItems/BuildMonitor

# The other built-in status items and their base, against stand-ins;
# t_StatusItems starts a private Xvfb and reads the bundles built in
# ../../StatusItems (gmake in Menu first).  Every item file finds
# its strings as in a bundle, and its icons in the built bundles
# (BuiltStatusItemImage in the test).
# The tests of the items' own helpers (RAMUsage.h, the Bluetooth menu
# state, the CPU governor the CPU item asks) build here too, against the
# same sources.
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
# Shared with t_BluetoothMenuState below, so built the way that test
# builds them; in a tool the item's strings and the program's are one.
$(ITEMS)/Bluetooth/BluetoothMenuState.m_FILE_FLAGS += $(ARCFLAGS)
$(ITEMS)/Bluetooth/BluetoothMenuRefresher.m_FILE_FLAGS += $(ARCFLAGS)
# The bundles' strings, so the tool (the items' bundle here) speaks German
# as they do.
t_StatusItems_HAS_RESOURCE_BUNDLE = yes
t_StatusItems_RESOURCE_FILES = $(ITEMS)/Shared/English.lproj $(ITEMS)/Shared/German.lproj \
	$(ITEMS)/Shared/Japanese.lproj
t_StatusItems_INCLUDE_DIRS += -I$(ITEMS)/Shared -I$(STATUSBAR) -I$(ITEMS)/RAM \
	-I$(ITEMS)/Bluetooth -I../../../Energy -I../../../Keyboard \
	-I../../../Sound -I../../../Bluetooth -I/System/Library/Headers/CPUGovernorBackend \
	-I/System/Library/Headers/EnergyBackend -I/System/Library/Headers/KeyboardBackend \
	-I/System/Library/Headers/SoundBackend -I/System/Library/Headers/BluetoothBackend
BACKLIGHT = $(CURDIR)/../../../Libraries/BacklightBackend
t_StatusItems_LIB_DIRS += -L$(STATUSBAR)/obj -L$(BACKLIGHT)/obj
t_StatusItems_TOOL_LIBS += -lStatusBar -lBacklightBackend -lCPUGovernorBackend -lEnergyBackend \
	-lKeyboardBackend -lSoundBackend -lBluetoothBackend -ldispatch -lgnustep-gui -lX11
t_StatusItems_LDFLAGS += -Wl,--disable-new-dtags -Wl,-rpath,$(STATUSBAR)/obj \
	-Wl,-rpath,$(BACKLIGHT)/obj

t_RAMUsage_OBJC_FILES = t_RAMUsage.m
t_RAMUsage_INCLUDE_DIRS += -I$(ITEMS)/RAM
t_BluetoothMenuState_OBJC_FILES = t_BluetoothMenuState.m \
	$(ITEMS)/Bluetooth/BluetoothMenuState.m $(ITEMS)/Bluetooth/BluetoothMenuRefresher.m
t_BluetoothMenuState_INCLUDE_DIRS += -I$(ITEMS)/Bluetooth -I../../../Bluetooth
t_BluetoothMenuState_TOOL_LIBS += -lBluetoothBackend -ldispatch
t_CPUGovernorBackend_OBJC_FILES = t_CPUGovernorBackend.m
t_CPUGovernorBackend_INCLUDE_DIRS += -I/System/Library/Headers/CPUGovernorBackend
t_CPUGovernorBackend_TOOL_LIBS += -lCPUGovernorBackend


# Tests of the parts Menu shares with other components (PrimaryMonitor with
# gershwin-workspace, the backlight with libBacklightBackend) and of what
# its status items use from Energy, Network and Sound.  They build like
# the tests above but include their headers by name.
ADDITIONAL_INCLUDE_DIRS += -I$(COMMON) -I../../../Tests
LIDBACKEND_UNAME_S := $(shell uname -s)
TEST_TOOL_NAME += t_WorldClockList t_WLANMenuListPolicy t_LidCloseOnce t_MenuBarLayout t_CaptivePortalBlock t_CaptivePortalWISPr t_JackSupport t_JackSupportLive t_SoundJackSettingsModel t_ALSABackendJack t_SoundJackAlertPolicy t_JackSupervisor t_JackSupervisorLive t_ProcessHogMonitor t_PrimaryMonitor t_PrimaryMonitorLive t_MenuBarGeometry t_NotificationCenter t_NotificationBus t_NotificationText t_NotificationIcon t_NotificationStackLayout t_NotificationShape t_GTKActionTarget t_MenuQuitPolicy t_MenuApplicationActivation t_ActionSearchFocus t_MenuPushGate t_MenuPowerKey t_MenuDesktopEntryNames t_AboutComputerInfo t_MenuInspector t_MenuProcessLiveness t_MenuWorkspaceApplication

# The Clock status item's list of world clocks.
SI = ../../StatusItems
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

# Where a GTK menu item is carried out, Foundation only.
t_GTKActionTarget_OBJC_FILES = t_GTKActionTarget.m $(COMMON)/GTKActionTarget.m
$(COMMON)/GTKActionTarget.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
# The Quit Menu adds for programs without one.
t_MenuQuitPolicy_OBJC_FILES = t_MenuQuitPolicy.m $(COMMON)/MenuQuitPolicy.m
t_MenuQuitPolicy_TOOL_LIBS += -lgnustep-gui
# The workspace application Log Out ends without a session supervisor.
t_MenuWorkspaceApplication_OBJC_FILES = t_MenuWorkspaceApplication.m $(COMMON)/MenuWorkspaceApplication.m
$(COMMON)/MenuWorkspaceApplication.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
t_MenuProcessLiveness_OBJC_FILES = t_MenuProcessLiveness.m $(COMMON)/MenuProcessLiveness.m
$(COMMON)/MenuQuitPolicy.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_MenuApplicationActivation_OBJC_FILES = t_MenuApplicationActivation.m $(COMMON)/MenuApplicationActivation.m
t_MenuApplicationActivation_TOOL_LIBS += -lX11
$(COMMON)/MenuApplicationActivation.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_MenuInspector_OBJC_FILES = t_MenuInspector.m $(COMMON)/MenuInspector.m
t_MenuInspector_TOOL_LIBS += -lgnustep-gui
$(COMMON)/MenuInspector.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_MenuDesktopEntryNames_OBJC_FILES = t_MenuDesktopEntryNames.m $(COMMON)/MenuDesktopEntryNames.m $(COMMON)/MenuQuitPolicy.m
t_MenuDesktopEntryNames_TOOL_LIBS += -lgnustep-gui
$(COMMON)/MenuDesktopEntryNames.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# What About This Computer reads from the system.
t_AboutComputerInfo_OBJC_FILES = t_AboutComputerInfo.m $(COMMON)/AboutComputerInfo.m
t_AboutComputerInfo_TOOL_LIBS += -lX11
$(COMMON)/AboutComputerInfo.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# EnergyLidCloseOnceArmer is Foundation-only and ships ARC (Libraries/
# EnergyBackend builds it that way); Testing.h is not ARC-safe, so link the
# unit as a separate object (per-file ARC flag below) rather than #include
# it into this test's own (non-ARC) translation unit.
t_LidCloseOnce_OBJC_FILES = t_LidCloseOnce.m ../../../Energy/EnergyLidCloseOnce.m
t_LidCloseOnce_OBJCFLAGS += -I../../../Energy
../../../Energy/EnergyLidCloseOnce.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# MenuBarLayout is Foundation-only (no display needed): the pure geometry
# that decides which titles and status items a bar of a given width can show.
t_MenuBarLayout_OBJC_FILES = t_MenuBarLayout.m $(COMMON)/MenuBarLayout.m

# The primary-monitor rule shared with gershwin-workspace, and the menu bar
# geometry built on it.  Foundation-only; PrimaryMonitor.m also holds the
# RandR query, so it links libX11 and libXrandr without opening a display.
t_PrimaryMonitor_OBJC_FILES = t_PrimaryMonitor.m $(COMMON)/PrimaryMonitor.m
t_PrimaryMonitor_TOOL_LIBS += -lXrandr -lX11
t_PrimaryMonitorLive_OBJC_FILES = t_PrimaryMonitorLive.m $(COMMON)/PrimaryMonitor.m
t_PrimaryMonitorLive_TOOL_LIBS += -lXrandr -lX11
t_MenuBarGeometry_OBJC_FILES = t_MenuBarGeometry.m $(COMMON)/MenuBarGeometry.m \
	$(COMMON)/PrimaryMonitor.m
t_MenuBarGeometry_TOOL_LIBS += -lXrandr -lX11

# When the search box closes because the focus went elsewhere.
t_ActionSearchFocus_OBJC_FILES = t_ActionSearchFocus.m $(COMMON)/ActionSearchFocus.m
$(COMMON)/ActionSearchFocus.m_FILE_FLAGS += $(ARCFLAGS)

# How often pushed menus are applied.
t_MenuPushGate_OBJC_FILES = t_MenuPushGate.m $(COMMON)/MenuPushGate.m $(COMMON)/MenuProcessLiveness.m
t_MenuPushGate_TOOL_LIBS += -ldispatch
$(COMMON)/MenuPushGate.m_FILE_FLAGS += $(ARCFLAGS)

# The power key: a short press asks, holding it shuts down.
t_MenuPowerKey_OBJC_FILES = t_MenuPowerKey.m $(COMMON)/MenuPowerKey.m
$(COMMON)/MenuPowerKey.m_FILE_FLAGS += $(ARCFLAGS)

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
# The Sound pane builds it without -Wextra, whose cast check flags the
# sort functions it hands to -sortedArrayUsingFunction:context:.
../../../Sound/JackSupport.m_FILE_FLAGS += -Wno-cast-function-type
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

# The hog finder reads ProcessInfo records from the Processes application's
# shared sampler sources.  The units are ARC; the test tool is not.  Flags are
# keyed by the path exactly as listed.
t_ProcessHogMonitor_OBJC_FILES = t_ProcessHogMonitor.m $(COMMON)/ProcessHogMonitor.m \
	../../../Processes/ProcessInfo.m ../../../Processes/ProcessHealth.m
t_ProcessHogMonitor_INCLUDE_DIRS += -I../../../Processes
$(COMMON)/ProcessHogMonitor.m_FILE_FLAGS += $(ARCFLAGS)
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
# GSDisplayServer.h declares a few methods without a return type; the
# bundle's makefile drops that warning for this file too.
$(SI)/Notifications/NotificationShape.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions \
	-Wno-missing-method-return-type

include $(GNUSTEP_MAKEFILES)/test-tool.make

# The objects of the sources outside this directory land beside obj/,
# under their relative paths (obj/t_X.obj/../../Sources is ./Sources,
# ../../../Processes is ../Processes), where gnustep-make's clean does
# not look, so a clean build would reuse them.  Such a directory goes only
# while it holds nothing but objects and their dependency files.
OUTSIDE_OBJECT_DIRS = Sources StatusItems ../Processes ../Energy ../Network ../Sound \
	../Bluetooth ../Libraries
after-clean::
	@for d in $(OUTSIDE_OBJECT_DIRS); do \
		if [ -d "$$d" ] && [ -z "$$(find "$$d" -type f ! -name '*.o' ! -name '*.d')" ]; then \
			rm -rf "$$d"; \
		fi; \
	done

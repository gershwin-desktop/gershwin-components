include $(GNUSTEP_MAKEFILES)/common.make

# The tests of what stays here although Menu itself is built from
# rewrite/Menu: the parts it shares with the rewrite, and code of other
# components (Energy, Network, Sound, Processes) and of the rewrite's
# status items that these tests have covered since before the rewrite.

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_CPUGovernorBackend t_WorldClockList t_WLANMenuListPolicy t_LidCloseOnce t_MenuBarLayout t_CaptivePortalBlock t_CaptivePortalWISPr t_JackSupport t_JackSupportLive t_SoundJackSettingsModel t_ALSABackendJack t_SoundJackAlertPolicy t_JackSupervisor t_JackSupervisorLive t_ProcessHogMonitor t_PrimaryMonitor t_PrimaryMonitorLive t_MenuBarGeometry t_NotificationCenter t_NotificationBus t_NotificationText t_NotificationIcon t_NotificationStackLayout t_NotificationShape t_GTKActionTarget t_MenuQuitPolicy t_MenuApplicationActivation t_ActionSearchFocus t_MenuPushGate t_MenuPowerKey t_MenuDesktopEntryNames t_AboutComputerInfo t_BluetoothMenuState t_RAMUsage t_MenuInspector t_MenuProcessLiveness t_MenuWorkspaceApplication

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I../..
# Testing.h releases its own objects, so the tests are built without ARC.
ADDITIONAL_OBJCFLAGS += -fobjc-runtime=gnustep-2.0 -Wno-unused-parameter
ADDITIONAL_INCLUDE_DIRS += -I../..
# GUI tools start in the plain theme (GSTestPlainTheme.h says why)
ADDITIONAL_INCLUDE_DIRS += -I../../../Tests

# The system the tools are built on, for what only some systems link.
LIDBACKEND_UNAME_S := $(shell uname -s)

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
../../MenuQuitPolicy.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_MenuApplicationActivation_OBJC_FILES = t_MenuApplicationActivation.m ../../MenuApplicationActivation.m
t_MenuApplicationActivation_TOOL_LIBS += -lX11
../../MenuApplicationActivation.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_MenuInspector_OBJC_FILES = t_MenuInspector.m ../../MenuInspector.m
t_MenuInspector_TOOL_LIBS += -lgnustep-gui
../../MenuInspector.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_MenuDesktopEntryNames_OBJC_FILES = t_MenuDesktopEntryNames.m ../../MenuDesktopEntryNames.m ../../MenuQuitPolicy.m
t_MenuDesktopEntryNames_TOOL_LIBS += -lgnustep-gui
../../MenuDesktopEntryNames.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# What About This Computer reads from the system.
t_AboutComputerInfo_OBJC_FILES = t_AboutComputerInfo.m ../../AboutComputerInfo.m
t_AboutComputerInfo_TOOL_LIBS += -lX11
../../AboutComputerInfo.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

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

# When the search box closes because the focus went elsewhere.
t_ActionSearchFocus_OBJC_FILES = t_ActionSearchFocus.m ../../ActionSearchFocus.m
../../ActionSearchFocus.m_FILE_FLAGS += $(ARCFLAGS)

# How often pushed menus are applied.
t_MenuPushGate_OBJC_FILES = t_MenuPushGate.m ../../MenuPushGate.m ../../MenuProcessLiveness.m
t_MenuPushGate_TOOL_LIBS += -ldispatch
../../MenuPushGate.m_FILE_FLAGS += $(ARCFLAGS)

# The power key: a short press asks, holding it shuts down.
t_MenuPowerKey_OBJC_FILES = t_MenuPowerKey.m ../../MenuPowerKey.m
../../MenuPowerKey.m_FILE_FLAGS += $(ARCFLAGS)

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

# RAMUsedKB is a header-only C function, so the test needs nothing else.
t_RAMUsage_OBJC_FILES = t_RAMUsage.m
t_RAMUsage_OBJCFLAGS += -I$(SI)/RAM

include $(GNUSTEP_MAKEFILES)/test-tool.make

# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Menu.app, the desktop's menu bar, built from the rewrite (PLAN.md).  The
# old Menu is gone from this branch; the pure, tested parts it shared with
# the rewrite stay in ../../Menu, with the toolkit modules, and are
# compiled from there, so dev's fixes to them still merge here.

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM
ifeq ($(GNUSTEP_MAKEFILES),)
 export PATH := $(PATH):/System/Library/Tools
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := /System/Library/Makefiles
endif
export GNUSTEP_MAKEFILES
include $(GNUSTEP_MAKEFILES)/common.make

APP_NAME = Menu
VERSION = 0.1
Menu_INSTALL_DIR = /System/Library/CoreServices/Applications

OLD = ../../Menu
SHARED_FILES = \
	$(OLD)/PrimaryMonitor.m \
	$(OLD)/MenuBarGeometry.m \
	$(OLD)/MenuInspector.m \
	$(OLD)/MenuQuitPolicy.m \
	$(OLD)/MenuDesktopEntryNames.m \
	$(OLD)/MenuPushGate.m \
	$(OLD)/MenuProcessLiveness.m \
	$(OLD)/MenuItemsFolder.m \
	$(OLD)/MenuBarCover.m

Menu_OBJC_FILES = \
	Sources/main.m \
	Sources/Model/MBMenuNode.m \
	Sources/Model/MBNormalizeMenu.m \
	Sources/Native/MBDOThread.m \
	Sources/Native/MBNativeSource.m \
	Sources/Core/MBBarState.m \
	Sources/Core/MBAppNames.m \
	Sources/Core/MBCore.m \
	Sources/Core/MBShortcutSet.m \
	Sources/X/MBXErrorTrap.m \
	Sources/X/MBXFocus.m \
	Sources/X/MBXThread.m \
	Sources/X/MBXGrabs.m \
	Sources/X/MBXFocusReturn.m \
	Sources/BarUI/MBBarWindow.m \
	Sources/BarUI/MBBarMenuView.m \
	Sources/BarUI/MBBarController.m \
	Sources/BarUI/MBBarSplit.m \
	Sources/BarUI/MBMenuKeyboard.m \
	Sources/BarUI/MBMenuIcon.m \
	Sources/System/MBSystemMenu.m \
	$(SHARED_FILES)

ADDITIONAL_INCLUDE_DIRS += -ISources -ISources/Model -ISources/Native -ISources/Core -ISources/X \
	-ISources/BarUI -ISources/System -I$(OLD)
ADDITIONAL_OBJCFLAGS += -fobjc-arc -fobjc-arc-exceptions -fobjc-runtime=gnustep-2.0 \
	-Wall -Wextra -Wno-unused-parameter
# The old MenuPushGate.m checks held pushes on a dispatch queue.
ADDITIONAL_GUI_LIBS += -lXrandr -lX11 -ldispatch

# About This Computer, Force Quit and the system commands (S8).  The Force
# Quit panel reads the process table with the Processes application's
# sampler, which spells ARC as GS_WITH_ARC; Sleep asks libEnergyBackend.
PROC = ../../Processes
Menu_OBJC_FILES += \
	Sources/System/MBSystemCommands.m \
	Sources/System/MBSystemHost.m \
	Sources/System/MBAboutPanel.m \
	Sources/System/MBPowerKeyDevice.m \
	Sources/Quit/MBForceQuitPanel.m \
	Sources/Quit/MBRunningApplications.m \
	Sources/Quit/MBQuitAction.m \
	$(OLD)/AboutComputerInfo.m \
	$(OLD)/MenuPowerKey.m \
	$(OLD)/MenuCloseKey.m \
	$(OLD)/ProcessHogMonitor.m \
	$(OLD)/MenuWorkspaceApplication.m \
	$(PROC)/ProcessSampler.m \
	$(PROC)/ProcessInfo.m \
	$(PROC)/ProcessHealth.m
$(PROC)/ProcessSampler.m_FILE_FLAGS += -DGS_WITH_ARC=1
$(PROC)/ProcessInfo.m_FILE_FLAGS += -DGS_WITH_ARC=1
$(PROC)/ProcessHealth.m_FILE_FLAGS += -DGS_WITH_ARC=1
ADDITIONAL_INCLUDE_DIRS += -ISources/Quit -I$(PROC) -I../../Energy \
	-I/System/Library/Headers/EnergyBackend
ADDITIONAL_GUI_LIBS += -lEnergyBackend

# D-Bus and the DBusMenu source (S5): libdbus as the old Menu links it on
# every system; the shortcut parser reads GTK's catalogs with dgettext,
# which the BSDs keep in libintl.
Menu_OBJC_FILES += \
	Sources/DBus/MBDBus.m \
	Sources/DBus/MBDBusShortcut.m \
	Sources/DBus/MBDBusMenuLayout.m \
	Sources/DBus/MBDBusRegistry.m \
	Sources/DBus/MBDBusMenuSource.m \
	Sources/DBus/MBGMenuModel.m \
	Sources/DBus/MBGMenuSource.m \
	$(OLD)/GTKActionTarget.m
DBUS_CFLAGS := $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
ADDITIONAL_INCLUDE_DIRS += -ISources/DBus
ADDITIONAL_CPPFLAGS += $(DBUS_CFLAGS)
ADDITIONAL_GUI_LIBS += -ldbus-1
UNAME_S := $(shell uname -s)
ifeq ($(UNAME_S),FreeBSD)
ADDITIONAL_GUI_LIBS += -lintl
endif
ifeq ($(UNAME_S),NextBSD)
ADDITIONAL_GUI_LIBS += -lintl
endif
ifeq ($(UNAME_S),OpenBSD)
ADDITIONAL_GUI_LIBS += -L/usr/local/lib -lintl
endif

# Takeover, crash handler, start and exit (S10).  The BSDs keep
# backtrace() in libexecinfo.
Menu_OBJC_FILES += \
	Sources/System/MBLifecycle.m \
	Sources/System/MBTakeover.m \
	Sources/System/MBCrashHandler.m
ifneq ($(filter FreeBSD NextBSD OpenBSD,$(UNAME_S)),)
ADDITIONAL_GUI_LIBS += -lexecinfo
endif

# The search (S7); the focus rule of its box and the windowless program
# brought forward are shared with the old Menu.
Menu_OBJC_FILES += \
	Sources/Search/MBSearchIndex.m \
	Sources/Search/MBSearchPanel.m \
	$(OLD)/ActionSearchFocus.m \
	$(OLD)/MenuApplicationActivation.m
ADDITIONAL_INCLUDE_DIRS += -ISources/Search

# Media (S9): the media keys, MPRIS and the native player, and the
# media control service.  The backlight is libBacklightBackend (the old
# Menu's backends, S12), which the Brightness status item loads too: one
# copy of its classes in the process.  The library built in this tree is
# preferred.  The sound and network backends are the libraries the old
# Menu links.  The executable exports its symbols, so the old Menu's media
# status item finds MediaHub in it.
BACKLIGHT = ../../Libraries/BacklightBackend
Menu_OBJC_FILES += \
	Sources/Media/MBMediaKeys.m \
	Sources/Media/MBMPRIS.m \
	Sources/Media/MBMediaHub.m
ADDITIONAL_INCLUDE_DIRS += -ISources/Media -I../../MediaRemote \
	-I/System/Library/Headers/SoundBackend -I/System/Library/Headers/NetworkBackend
ADDITIONAL_LIB_DIRS += $(if $(wildcard $(BACKLIGHT)/obj/libBacklightBackend.so),-L$(BACKLIGHT)/obj)
ADDITIONAL_GUI_LIBS += -lSoundBackend -lNetworkBackend -lBacklightBackend
Menu_LDFLAGS += -Wl,--export-dynamic

# Status items (S11): the host of libStatusBar's items, which links the
# library built in this tree when there is one.  The overflow rule is
# shared with the old Menu.  The built-in items are bundles of their own,
# built here and installed under a temporary name and renamed into place,
# as a running Menu has the installed copy mapped (Q436).
STATUSBAR = ../../Libraries/StatusBar
Menu_OBJC_FILES += \
	Sources/StatusItems/MBStatusItemsLayout.m \
	Sources/StatusItems/MBStatusItemsHost.m \
	Sources/StatusItems/MBTrayModel.m \
	Sources/StatusItems/MBTrayHost.m \
	Sources/StatusItems/MBXEmbedTrayModel.m \
	Sources/StatusItems/MBXEmbedTray.m \
	$(OLD)/MenuBarLayout.m
ADDITIONAL_INCLUDE_DIRS += -ISources/StatusItems -I$(STATUSBAR)
ADDITIONAL_LIB_DIRS += $(if $(wildcard $(STATUSBAR)/obj/libStatusBar.so),-L$(STATUSBAR)/obj)
# Also ahead of the domains' folders, which gnustep-make puts first: an
# installed older copy would otherwise be linked.
ADDITIONAL_LDFLAGS += $(if $(wildcard $(STATUSBAR)/obj/libStatusBar.so),-L$(STATUSBAR)/obj)
ADDITIONAL_GUI_LIBS += -lStatusBar
# All but the Clock share StatusItems/Shared (Shared.make): the refresh,
# the menu, the strings, the icons rendered as Menu's.
STATUS_ITEMS = Clock Notifications Media WLAN BuildMonitor \
	Battery CPU RAM Brightness Keyboard Sound Bluetooth
STATUS_ITEMS_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/StatusItems

include $(GNUSTEP_MAKEFILES)/application.make

# The toolkit modules (GTK, Qt, Java, Tk, egui) hand other programs'
# menus to Menu; they are plain make, so MAKEFLAGS= gives them a clean
# slate.  A system without a toolkit's headers builds the rest.
TOOLKIT_MODULES = ../../Menu/ToolkitModules

after-all::
	@for d in $(STATUS_ITEMS); do $(MAKE) -C StatusItems/$$d MAKEFLAGS= all || exit 1; done
	@(cd $(TOOLKIT_MODULES) && MAKEFLAGS= $(MAKE) all) || echo "  (toolkit modules skipped - see the errors above)"

# A running Menu has the installed executable mapped, and gnustep-make's
# copy would rewrite it in place, which crashes it (Q436).  The installed
# application is renamed out of the way first, so the running one keeps
# its files until it restarts.  MenuNext.app, the name the rewrite had
# while it was tested beside the old Menu, goes too, and so do the old
# Menu's menu extras, which nothing loads any more.
INSTALLED_APP = $(DESTDIR)$(Menu_INSTALL_DIR)/Menu.app
OLD_MENU_EXTRAS = Clock Battery CPU RAM WLAN Sound Brightness BuildMonitor \
	Keyboard Bluetooth Media Notifications

before-install::
	@rm -rf "$(INSTALLED_APP).old"
	@if [ -e "$(INSTALLED_APP)" ]; then mv "$(INSTALLED_APP)" "$(INSTALLED_APP).old"; fi

after-install::
	@rm -rf "$(INSTALLED_APP).old" "$(DESTDIR)$(Menu_INSTALL_DIR)/MenuNext.app"
	@for d in $(OLD_MENU_EXTRAS); do rm -rf "$(DESTDIR)/System/Library/MenuExtras/$$d.gsmenuextra"; done
	@rmdir "$(DESTDIR)/System/Library/MenuExtras" 2>/dev/null || true
	@(cd $(TOOLKIT_MODULES) && MAKEFLAGS= $(MAKE) all && MAKEFLAGS= $(MAKE) install DESTDIR=$(DESTDIR)) || exit 1
	@mkdir -p "$(DESTDIR)$(STATUS_ITEMS_DIR)"
	@for d in $(STATUS_ITEMS); do \
		t="$(DESTDIR)$(STATUS_ITEMS_DIR)/$$d.bundle"; \
		rm -rf "$$t.new" "$$t.old" && cp -R "StatusItems/$$d/$$d.bundle" "$$t.new" && \
		{ if [ -e "$$t" ]; then mv "$$t" "$$t.old"; fi; } && \
		mv "$$t.new" "$$t" && rm -rf "$$t.old" || exit 1; \
	done

after-clean::
	@for d in $(STATUS_ITEMS); do $(MAKE) -C StatusItems/$$d MAKEFLAGS= clean; done
	@(cd $(TOOLKIT_MODULES) && MAKEFLAGS= $(MAKE) clean) || true

# The objects of sources outside this directory land beside it, under their
# relative paths (obj/Menu.obj/../../Menu is ./Menu; the status items'
# and Tests/Unit's go there too), where gnustep-make's clean does not look,
# so a clean build would reuse them.  Such a directory goes only while it
# holds nothing but objects and their dependency files.
OUTSIDE_OBJECT_DIRS = Menu Processes
after-clean::
	@for d in $(OUTSIDE_OBJECT_DIRS); do \
		if [ -d "$$d" ] && [ -z "$$(find "$$d" -type f ! -name '*.o' ! -name '*.d')" ]; then \
			rm -rf "$$d"; \
		fi; \
	done

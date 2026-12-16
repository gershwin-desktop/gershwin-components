# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# MenuNext.app, the rewrite of Menu (PLAN.md), installed next to Menu.app.
# The pure, tested parts both Menus share stay in ../../Menu until the
# switch (phase 7) and are compiled from there, so there is one copy.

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

APP_NAME = MenuNext
VERSION = 0.1
MenuNext_INSTALL_DIR = /System/Library/CoreServices/Applications

OLD = ../../Menu
SHARED_FILES = \
	$(OLD)/PrimaryMonitor.m \
	$(OLD)/MenuBarGeometry.m \
	$(OLD)/MenuInspector.m \
	$(OLD)/MenuQuitPolicy.m \
	$(OLD)/MenuDesktopEntryNames.m \
	$(OLD)/MenuPushGate.m \
	$(OLD)/MenuProcessLiveness.m

MenuNext_OBJC_FILES = \
	Sources/main.m \
	Sources/Model/MBMenuNode.m \
	Sources/Model/MBNormalizeMenu.m \
	Sources/Native/MBDOThread.m \
	Sources/Native/MBNativeSource.m \
	Sources/Core/MBBarState.m \
	Sources/Core/MBAppNames.m \
	Sources/Core/MBCore.m \
	Sources/X/MBXErrorTrap.m \
	Sources/X/MBXFocus.m \
	Sources/X/MBXThread.m \
	Sources/BarUI/MBBarWindow.m \
	Sources/BarUI/MBBarMenuView.m \
	Sources/BarUI/MBBarController.m \
	Sources/System/MBSystemMenu.m \
	$(SHARED_FILES)

ADDITIONAL_INCLUDE_DIRS += -ISources -ISources/Model -ISources/Native -ISources/Core -ISources/X \
	-ISources/BarUI -ISources/System -I$(OLD)
ADDITIONAL_OBJCFLAGS += -fobjc-arc -fobjc-arc-exceptions -fobjc-runtime=gnustep-2.0 \
	-Wall -Wextra -Wno-unused-parameter
ADDITIONAL_GUI_LIBS += -lXrandr -lX11

include $(GNUSTEP_MAKEFILES)/application.make

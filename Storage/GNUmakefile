#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# GNUmakefile for Storage, which shows what fills a disk and helps to
# reclaim the space
#
# sudo drops GNUSTEP_MAKEFILES and the PATH to the GNUstep tools.
ifeq ($(GNUSTEP_MAKEFILES),)
 export PATH := $(PATH):/System/Library/Tools
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := /System/Library/Makefiles
endif
export GNUSTEP_MAKEFILES

include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM
GNUSTEP_SYSTEM_APPS := $(GNUSTEP_SYSTEM_APPS)/Utilities
GNUSTEP_LOCAL_APPS := $(GNUSTEP_LOCAL_APPS)/Utilities

APP_NAME = Storage
PACKAGE_NAME = Storage
Storage_PRINCIPAL_CLASS = NSApplication
Storage_APPLICATION_ICON = Storage.png
Storage_RESOURCE_FILES = obj/Icons/Storage.png obj/Icons/Disk.png
Storage_LANGUAGES = English German
Storage_LOCALIZED_RESOURCE_FILES = Localizable.strings

# The scanner, treemap and disk list are plain C, so the tests and the
# benchmark use them without a display.
ST_CORE = \
	Sources/Core/STScan.c \
	Sources/Core/STTreemap.c \
	Sources/Core/STKind.c \
	Sources/Core/STVolumes.c \
	Sources/Core/STBar.c \
	Sources/Core/STLayout.c

ST_OBJC = \
	Sources/Model/STFormat.m \
	Sources/Model/STTrash.m \
	Sources/Model/STScanModel.m \
	Sources/UI/STAppearance.m \
	Sources/UI/STCells.m \
	Sources/UI/STPathBar.m \
	Sources/UI/STKindsView.m \
	Sources/UI/STTreemapView.m \
	Sources/UI/STDisksLayout.m \
	Sources/UI/STDisksView.m \
	Sources/UI/STWorkspace.m \
	Sources/UI/STMainWindow.m \
	Sources/UI/STWindowController.m \
	Sources/UI/STAppDelegate.m \
	Sources/UI/main.m

Storage_C_FILES = $(ST_CORE)
Storage_OBJC_FILES = $(ST_OBJC)

$(foreach f,$(ST_OBJC),$(eval $(f)_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions))

ADDITIONAL_INCLUDE_DIRS += -I. -ISources/Core -ISources/Model -ISources/UI
ADDITIONAL_OBJCFLAGS += -Wall
ADDITIONAL_CFLAGS += -Wall -std=gnu11 -pthread
ADDITIONAL_LDFLAGS += -pthread
ADDITIONAL_GUI_LIBS += -lm

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/application.make

-include GNUmakefile.postamble

# The icons are drawn from their SVG sources at build time with
# svgconvert (built from svgconvert/ in this tree), so no rendered image
# is kept in git and no external image converter is needed.  An installed
# svgconvert is used, else the one built in the tree.  Defined after
# application.make so these rules do not become the default goal.
SVGCONVERT := $(shell command -v svgconvert 2>/dev/null || { test -x /System/Library/Tools/svgconvert && echo /System/Library/Tools/svgconvert; } || { test -x ../svgconvert/obj/svgconvert && echo ../svgconvert/obj/svgconvert; })
ST_ICONS = obj/Icons/Storage.png obj/Icons/Disk.png

obj/Icons/%.png: Resources/%.svg
	@test -n "$(SVGCONVERT)" || { echo "error: svgconvert not found in PATH, /System/Library/Tools or ../svgconvert/obj; Storage draws its icons with it (build svgconvert/ from gershwin-components first)" >&2; exit 1; }
	@mkdir -p obj/Icons
	@$(SVGCONVERT) -background none $< -resize 128x128 $@

before-all:: $(ST_ICONS)

before-install::
	mkdir -p $(GNUSTEP_APPS)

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

LIBRARY_NAME = libCatalogTaskUI
VERSION = 1.0

# What an application that installs programs from a list needs: the list
# cell, the filter field, the cached download of the list and of its icons, the progress
# window with its row and time estimate, and the log window. Its texts are
# looked up in the main bundle, so each application translates them in its own
# Localizable.strings.
libCatalogTaskUI_OBJC_FILES = \
	BWCachedDownload.m \
	BWFilterField.m \
	BWIconLoader.m \
	BWListCell.m \
	BWLogWindowController.m \
	BWProgressEstimate.m \
	BWProgressPanel.m \
	BWProgressRow.m \
	BWToolPath.m

libCatalogTaskUI_HEADER_FILES = \
	BWCachedDownload.h \
	BWFilterField.h \
	BWIconLoader.h \
	BWListCell.h \
	BWListEntry.h \
	BWLogWindowController.h \
	BWProgressEstimate.h \
	BWProgressPanel.h \
	BWProgressRow.h \
	BWToolPath.h

libCatalogTaskUI_HEADER_FILES_INSTALL_DIR = CatalogTaskUI
libCatalogTaskUI_FRAMEWORKS_DEPEND_UPON = AppKit Foundation

# These sources use manual retain/release, like the applications they serve.
libCatalogTaskUI_OBJCFLAGS += -Wall -Wextra -Wno-unused-parameter

include $(GNUSTEP_MAKEFILES)/library.make

# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# StatusItems.bundle: loaded into every GNUstep program through the
# GSAppKitUserBundles default; the program's status items then appear in
# Menu (libStatusBar's SBRemote.h).  Built after libStatusBar, in the
# directory above.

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

BUNDLE_NAME = StatusItems
BUNDLE_EXTENSION = .bundle

StatusItems_OBJC_FILES = StatusItemsBundle.m
StatusItems_PRINCIPAL_CLASS = StatusItemsBundle
# The library of the tree when it is built, else the installed one; named
# in full because BSD linkers refuse undefined symbols.
StatusItems_BUNDLE_LIBS = $(if $(wildcard ../obj/libStatusBar.so),-L../obj) -lStatusBar -lgnustep-gui -lgnustep-base -lobjc

ADDITIONAL_INCLUDE_DIRS += -I..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -fobjc-arc

include $(GNUSTEP_MAKEFILES)/bundle.make

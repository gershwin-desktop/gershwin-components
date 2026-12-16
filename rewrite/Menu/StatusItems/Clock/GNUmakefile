# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The clock status item.  Its principal class makes an NSStatusItem through
# [NSStatusBar systemStatusBar] and nothing else of Menu's: it imports the
# status bar interface's header and links no library of ours.  The world
# clock's list is the old Clock extra's, compiled from there.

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

BUNDLE_NAME = Clock
BUNDLE_EXTENSION = .bundle
Clock_PRINCIPAL_CLASS = ClockStatusItem
Clock_OBJC_FILES = ClockStatusItem.m ../../../../Menu/MenuExtras/ClockExtra/WorldClockList.m

ADDITIONAL_INCLUDE_DIRS += -I../../../../Libraries/StatusBar -I../../../../Menu/MenuExtras/ClockExtra
ADDITIONAL_OBJCFLAGS += -fobjc-arc -fobjc-arc-exceptions -fobjc-runtime=gnustep-2.0 \
	-Wall -Wextra -Wno-unused-parameter

include $(GNUSTEP_MAKEFILES)/bundle.make

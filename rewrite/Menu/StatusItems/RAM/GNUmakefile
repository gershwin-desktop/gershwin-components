# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The RAM status item: the memory in use on the bar.  How FreeBSD's
# counts become the memory in use is the old RAM extra's RAMUsage.h.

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

BUNDLE_NAME = RAM
BUNDLE_EXTENSION = .bundle
RAM_PRINCIPAL_CLASS = RAMStatusItem
RAM_OBJC_FILES = RAMStatusItem.m
ICONS = ram
ADDITIONAL_INCLUDE_DIRS += -I../../../../Menu/MenuExtras/RAMExtra

SHARED_CODE = yes
STRINGS = yes

include ../Shared/Shared.make
include $(GNUSTEP_MAKEFILES)/bundle.make

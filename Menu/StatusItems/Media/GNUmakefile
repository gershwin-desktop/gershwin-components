# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The media status item.  It speaks no D-Bus: it asks the media hub of the
# Menu that loads it, found by name at run time.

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

BUNDLE_NAME = Media
BUNDLE_EXTENSION = .bundle
Media_PRINCIPAL_CLASS = MediaStatusItem
Media_OBJC_FILES = MediaStatusItem.m
SHARED_CODE = yes
STRINGS = yes
ICONS = media-play media-pause media-stop media-next media-previous

include ../Shared/Shared.make
include $(GNUSTEP_MAKEFILES)/bundle.make

# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The Brightness status item: the display's backlight, through
# libBacklightBackend, the same backend Menu's brightness keys use.  The
# library built in this tree is preferred.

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

BUNDLE_NAME = Brightness
BUNDLE_EXTENSION = .bundle
Brightness_PRINCIPAL_CLASS = BrightnessStatusItem
Brightness_OBJC_FILES = BrightnessStatusItem.m
ICONS = brightness

BACKLIGHT = ../../../Libraries/BacklightBackend
ADDITIONAL_INCLUDE_DIRS += -I../../Sources/Common
ADDITIONAL_LIB_DIRS += $(if $(wildcard $(BACKLIGHT)/obj/libBacklightBackend.so),-L$(BACKLIGHT)/obj)
Brightness_BUNDLE_LIBS += -lBacklightBackend

SHARED_CODE = yes
STRINGS = yes

include ../Shared/Shared.make
include $(GNUSTEP_MAKEFILES)/bundle.make

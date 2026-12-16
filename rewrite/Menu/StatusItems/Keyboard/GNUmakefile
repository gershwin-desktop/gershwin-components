# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The Keyboard status item: the keyboard layout, switched from its menu.
# The layouts and the saved choice come from libKeyboardBackend, shared
# with the Keyboard pane and the layout applied at login.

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

BUNDLE_NAME = Keyboard
BUNDLE_EXTENSION = .bundle
Keyboard_PRINCIPAL_CLASS = KeyboardStatusItem
Keyboard_OBJC_FILES = KeyboardStatusItem.m
ICONS =

ADDITIONAL_INCLUDE_DIRS += -I../../../../Keyboard -I/System/Library/Headers/KeyboardBackend
Keyboard_BUNDLE_LIBS += -lKeyboardBackend -ldispatch

SHARED_CODE = yes
STRINGS = yes

include ../Shared/Shared.make
include $(GNUSTEP_MAKEFILES)/bundle.make

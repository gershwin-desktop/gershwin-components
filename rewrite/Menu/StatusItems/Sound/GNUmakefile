# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The Sound status item: the output volume, muting, and JACK kept running
# while the person has it on.  The sound system is libSoundBackend, shared
# with the Sound pane.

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

BUNDLE_NAME = Sound
BUNDLE_EXTENSION = .bundle
Sound_PRINCIPAL_CLASS = SoundStatusItem
Sound_OBJC_FILES = SoundStatusItem.m
ICONS = volume-high volume-low volume-medium volume-muted

ADDITIONAL_INCLUDE_DIRS += -I../../../../Sound -I/System/Library/Headers/SoundBackend
Sound_BUNDLE_LIBS += -lSoundBackend -ldispatch

SHARED_CODE = yes
STRINGS = yes

include ../Shared/Shared.make
include $(GNUSTEP_MAKEFILES)/bundle.make

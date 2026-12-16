# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# libBacklightBackend: the display backlight of each system (sysfs, the
# FreeBSD backlight device, wscons), for Menu's brightness keys and the
# Brightness status item.  One library rather than a copy in each, as a
# class may be loaded only once into a process.  The sources stay in
# Menu/ until the rewrite replaces it; the old Menu still compiles them
# itself.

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

LIBRARY_NAME = libBacklightBackend
VERSION = 1.0

# Named without their directory and found through vpath, so every object
# stays inside obj/.
vpath %.m ../../Menu
libBacklightBackend_OBJC_FILES = \
	BacklightBackend.m \
	SysfsBacklightBackend.m \
	FreeBSDBacklightBackend.m \
	WsconsBacklightBackend.m

libBacklightBackend_HEADER_FILES_DIR = ../../Menu
libBacklightBackend_HEADER_FILES = BacklightBackend.h
libBacklightBackend_HEADER_FILES_INSTALL_DIR = BacklightBackend
libBacklightBackend_FRAMEWORKS_DEPEND_UPON = Foundation
libBacklightBackend_INCLUDE_DIRS += -I../../Menu
libBacklightBackend_OBJCFLAGS += -Wall -Wextra -Werror -fobjc-arc -fobjc-arc-exceptions

include $(GNUSTEP_MAKEFILES)/library.make

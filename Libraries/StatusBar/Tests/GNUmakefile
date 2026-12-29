# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# libStatusBar's unit tests (ObjectTesting).  Hand-written: `gmake`, then
# ./obj/t_StatusBar with DISPLAY set to a private X server.  They link the
# library built in the directory above, not an installed copy.

ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := /System/Library/Makefiles
endif
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_StatusBar t_StatusRemote

LIB_DIR := $(CURDIR)/..
ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I$(LIB_DIR)
# Testing.h releases its own objects, so the tests are built without ARC.
ADDITIONAL_OBJCFLAGS += -fobjc-runtime=gnustep-2.0 -Wall -Wextra -Wno-unused-parameter
# GNUstep.sh puts the installed libraries in LD_LIBRARY_PATH, which beats
# a DT_RUNPATH but not a DT_RPATH, hence --disable-new-dtags.
# -L here too: gnustep-make puts the domains' folders first, where an
# installed older library would be found.
ADDITIONAL_LDFLAGS += -L$(LIB_DIR)/obj -Wl,--disable-new-dtags -Wl,-rpath,$(LIB_DIR)/obj

t_StatusBar_OBJC_FILES = t_StatusBar.m
# libStatusBar uses dispatch_once; FreeBSD's linker wants the library named.
t_StatusBar_TOOL_LIBS += -L$(LIB_DIR)/obj -lStatusBar -lgnustep-gui -ldispatch

# The pair of a program's client and Menu's host, in one process; the
# library's private header is read for a bar of its own.
t_StatusRemote_OBJC_FILES = t_StatusRemote.m
t_StatusRemote_TOOL_LIBS += -L$(LIB_DIR)/obj -lStatusBar -lgnustep-gui -ldispatch

include $(GNUSTEP_MAKEFILES)/test-tool.make

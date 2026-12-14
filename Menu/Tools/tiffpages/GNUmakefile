#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Build-time helper of Menu (see main.m); Menu's GNUmakefile builds it and
# runs it from obj/. It is never installed.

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

TOOL_NAME = tiffpages
tiffpages_OBJC_FILES = main.m

# libtiff comes with gnustep-gui on every platform, but its headers are not
# on the default include path everywhere (the BSDs keep them in /usr/local).
TIFF_CFLAGS := $(shell pkg-config --cflags libtiff-4 2>/dev/null)
TIFF_LIBS := $(shell pkg-config --libs libtiff-4 2>/dev/null)
ifeq ($(TIFF_LIBS),)
$(error libtiff-4 not found by pkg-config; install the libtiff development package (libtiff-dev on Debian, tiff on the BSDs and Arch))
endif

ADDITIONAL_OBJCFLAGS += -Wall -Wextra -fobjc-arc $(TIFF_CFLAGS)
tiffpages_TOOL_LIBS += -lgnustep-gui $(TIFF_LIBS)

include $(GNUSTEP_MAKEFILES)/tool.make

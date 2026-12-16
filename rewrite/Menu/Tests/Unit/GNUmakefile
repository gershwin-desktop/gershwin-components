# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# MenuNext's unit tests (ObjectTesting).  Hand-written: run `gmake`, then
# each ./obj/t_*; never gnustep-tests here, which would replace this file.
# The live tests (t_FocusWindows, t_XErrorTrap) start a private Xvfb
# themselves.

ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := /System/Library/Makefiles
endif
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_BarState t_AppNames t_FocusWindows t_XErrorTrap

SRC = ../../Sources
OLD = ../../../../Menu
ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I$(SRC)/Model -I$(SRC)/Core -I$(SRC)/X -I$(OLD)
# Testing.h releases its own objects, so the tests are built without ARC;
# the sources under test are ARC, as in MenuNext.
ADDITIONAL_OBJCFLAGS += -fobjc-runtime=gnustep-2.0 -Wall -Wextra -Wno-unused-parameter
ARCFLAGS = -fobjc-arc -fobjc-arc-exceptions

t_BarState_OBJC_FILES = t_BarState.m $(SRC)/Core/MBBarState.m
$(SRC)/Core/MBBarState.m_FILE_FLAGS += $(ARCFLAGS)

t_AppNames_OBJC_FILES = t_AppNames.m $(SRC)/Core/MBAppNames.m \
	$(OLD)/MenuQuitPolicy.m $(OLD)/MenuDesktopEntryNames.m
$(SRC)/Core/MBAppNames.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/MenuQuitPolicy.m_FILE_FLAGS += $(ARCFLAGS)
$(OLD)/MenuDesktopEntryNames.m_FILE_FLAGS += $(ARCFLAGS)
t_AppNames_TOOL_LIBS += -lgnustep-gui

t_FocusWindows_OBJC_FILES = t_FocusWindows.m $(SRC)/X/MBXFocus.m $(SRC)/X/MBXThread.m \
	$(SRC)/X/MBXErrorTrap.m
$(SRC)/X/MBXFocus.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/X/MBXThread.m_FILE_FLAGS += $(ARCFLAGS)
$(SRC)/X/MBXErrorTrap.m_FILE_FLAGS += $(ARCFLAGS)
t_FocusWindows_TOOL_LIBS += -lX11

t_XErrorTrap_OBJC_FILES = t_XErrorTrap.m $(SRC)/X/MBXErrorTrap.m
t_XErrorTrap_TOOL_LIBS += -lX11

include $(GNUSTEP_MAKEFILES)/test-tool.make

# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Storage's window at a scale factor of 2: its minimum and a frame kept
# from a run at another scale.  Needs an X server: build with "gmake",
# then run ./obj/t_WindowScale with DISPLAY set to a private Xvfb.

include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_WindowScale

UI = ../../Sources/UI

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../.. -I../../Sources/Core -I$(UI)
ADDITIONAL_OBJCFLAGS += -Wall

# The window is built with ARC as it is in the application; the test tool
# is not, because the ObjectTesting macros retain and release explicitly.
$(UI)/STMainWindow.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_WindowScale_OBJC_FILES = t_WindowScale.m $(UI)/STMainWindow.m
t_WindowScale_TOOL_LIBS += -lgnustep-gui

include $(GNUSTEP_MAKEFILES)/test-tool.make

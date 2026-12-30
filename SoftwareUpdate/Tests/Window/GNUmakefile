# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Software Update's windows.  Needs an X server: build with "gmake", then
# run each ./obj/t_* tool with DISPLAY set to a private Xvfb.

include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_ProgressDetails

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../.. -I../../Models -I../../Controllers
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Wno-unused-parameter

# The window is built with ARC as it is in the application; the test tool
# is not, because the ObjectTesting macros retain and release explicitly.
../../Controllers/SWProgressWindowController.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions
../../Controllers/SWProgressPhase.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

t_ProgressDetails_OBJC_FILES = t_ProgressDetails.m \
	../../Controllers/SWProgressWindowController.m \
	../../Controllers/SWProgressPhase.m
t_ProgressDetails_TOOL_LIBS += -lgnustep-gui

include $(GNUSTEP_MAKEFILES)/test-tool.make

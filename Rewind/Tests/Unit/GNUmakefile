# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Unit tests for the Rewind pane: the schedule file as the snapshot job
# reads it, and what the controls write.  Build with "gmake", then run
# ./obj/t_* here (they read the pane's .lproj folders two levels up);
# t_RewindPane needs DISPLAY set to a private Xvfb.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_RewindSchedule t_RewindPane

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

t_RewindSchedule_OBJC_FILES = t_RewindSchedule.m ../../RewindSchedule.m
t_RewindPane_OBJC_FILES = t_RewindPane.m ../../RewindPane.m ../../RewindSchedule.m
t_RewindPane_TOOL_LIBS += -lPreferencePanes -lgnustep-gui

# The test macros release by hand, the pane is counted automatically.
../../RewindPane.m_FILE_FLAGS += -fobjc-arc
../../RewindSchedule.m_FILE_FLAGS += -fobjc-arc

include $(GNUSTEP_MAKEFILES)/test-tool.make

# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Unit tests for the tabbed pane: which tabs are made, and when a tab is told
# that it is in view.  Build with "gmake", then run ./obj/t_TabbedPane with
# DISPLAY set to a private Xvfb.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_TabbedPane

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

t_TabbedPane_OBJC_FILES = t_TabbedPane.m ../TabbedPane.m
t_TabbedPane_TOOL_LIBS += -lPreferencePanes -lgnustep-gui

include $(GNUSTEP_MAKEFILES)/test-tool.make

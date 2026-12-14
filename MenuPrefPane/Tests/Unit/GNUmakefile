# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Headless unit tests for the Menu pane: which menu extras it lists, which
# it shows as on, and what it leaves of Menu's settings.  Build with
# "gmake", then run ./obj/t_MenuExtrasList.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_MenuExtrasList

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

t_MenuExtrasList_OBJC_FILES = t_MenuExtrasList.m ../../MenuControllerPrefPane.m
# The pane builds its view with AppKit; the tests never open a window.
t_MenuExtrasList_TOOL_LIBS += -lgnustep-gui

include $(GNUSTEP_MAKEFILES)/test-tool.make

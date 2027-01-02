# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Unit tests for the Date and Time pane's rules.  Build with "gmake", then run
# ./obj/t_TimeZoneRules here.  Nothing of the system is changed.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_TimeZoneRules

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

t_TimeZoneRules_OBJC_FILES = t_TimeZoneRules.m ../../TimeZoneRules.m

# The test is built like the Rewind ones: only the sources under test use ARC.
../../TimeZoneRules.m_FILE_FLAGS += -fobjc-arc

include $(GNUSTEP_MAKEFILES)/test-tool.make

# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Unit tests for the Defaults pane's rules.  Build with "gmake", then run
# ./obj/t_DefaultsRules here.  The user's defaults are not touched.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_DefaultsRules

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

t_DefaultsRules_OBJC_FILES = t_DefaultsRules.m ../../DefaultsRules.m

# The test is built like the Rewind ones: only the sources under test use ARC.
../../DefaultsRules.m_FILE_FLAGS += -fobjc-arc

include $(GNUSTEP_MAKEFILES)/test-tool.make

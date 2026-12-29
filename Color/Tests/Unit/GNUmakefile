# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Unit tests for what the Color pane reads from an ICC profile and keeps per
# display (t_ProfileParser), and the gamma ramps it loads (t_ProfileApplier;
# with DISPLAY set to a private Xvfb it also checks the display's gamma
# table).  The profiles are made by the test with lcms2, so no installed
# profiles are needed.  Build with "gmake", then run ./obj/t_*.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_ProfileParser t_ProfileApplier

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

# Without lcms2 the pane is not built either; the tool then only says so,
# which the unit test runner reports as skipped.
ifeq ($(shell pkg-config --exists lcms2 2>/dev/null && echo yes),yes)
t_ProfileParser_OBJC_FILES = t_ProfileParser.m ../../ProfileParser.m ../../DisplayManager.m
t_ProfileParser_TOOL_LIBS += $(shell pkg-config --libs lcms2) -lXrandr -lX11
t_ProfileApplier_OBJC_FILES = t_ProfileApplier.m ../../ProfileApplier.m
t_ProfileApplier_TOOL_LIBS += $(shell pkg-config --libs lcms2) -lXrandr -lX11 -lm
ADDITIONAL_OBJCFLAGS += $(shell pkg-config --cflags lcms2)
else
t_ProfileParser_OBJC_FILES = t_ProfileParser.m
t_ProfileApplier_OBJC_FILES = t_ProfileApplier.m
ADDITIONAL_CPPFLAGS += -DCOLOR_TESTS_WITHOUT_LCMS2
endif

include $(GNUSTEP_MAKEFILES)/test-tool.make

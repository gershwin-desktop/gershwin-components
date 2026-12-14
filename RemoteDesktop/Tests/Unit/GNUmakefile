# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Headless unit tests for the keys the VNC viewer sends.  Build with
# "gmake", then run ./obj/t_VNCKeys.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_VNCKeys

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../.. $(shell pkg-config --cflags x11 2>/dev/null)
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

t_VNCKeys_OBJC_FILES = t_VNCKeys.m ../../VNCKeys.m

include $(GNUSTEP_MAKEFILES)/test-tool.make

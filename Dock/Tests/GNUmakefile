# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later

# Build with "gmake", then run ./obj/t_DockSettings.
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_DockSettings
t_DockSettings_OBJC_FILES = t_DockSettings.m ../DockSettings.m

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

include $(GNUSTEP_MAKEFILES)/test-tool.make

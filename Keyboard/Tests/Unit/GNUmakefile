# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Headless unit tests for what the Keyboard pane writes and reads: the login
# script, /etc/default/keyboard, the XKB layout list and setxkbmap -query.
# Build with "gmake", then run ./obj/t_KeyboardFiles and ./obj/t_XkbLists.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_KeyboardFiles t_XkbLists

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

t_KeyboardFiles_OBJC_FILES = t_KeyboardFiles.m ../../KeyboardSettings.m
# The backend is ARC, as in libKeyboardBackend; the tests are not, because
# the ObjectTesting macros retain and release explicitly.
t_XkbLists_OBJC_FILES = t_XkbLists.m ../../KeyboardBackend.m
../../KeyboardBackend.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

include $(GNUSTEP_MAKEFILES)/test-tool.make

# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Headless unit tests for what Phone gives the SIP stack: the account line,
# the URI it calls, the local address it registers from, and the server
# address found with avahi-browse.  Foundation only, so neither libre nor
# baresip is needed.  Build with "gmake", then run ./obj/t_PhoneSettings.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_PhoneSettings

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

# Phone is ARC; the test is not, because the ObjectTesting macros retain
# and release explicitly.
t_PhoneSettings_OBJC_FILES = t_PhoneSettings.m ../../PhoneSettings.m
../../PhoneSettings.m_FILE_FLAGS += -fobjc-arc

include $(GNUSTEP_MAKEFILES)/test-tool.make

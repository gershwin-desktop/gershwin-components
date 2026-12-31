#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Unit tests of OnDemand's windows. Build with "gmake", then run ./obj/t_*;
# they need DISPLAY set to a private X server.
#
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_ProgressWindow

# As a system folder, because its header compares signed with unsigned numbers.
ADDITIONAL_CPPFLAGS += -isystem $(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Wno-nullability-completeness -Wno-unused-parameter

vpath %.m .. ../../../Libraries/CatalogTaskUI
ADDITIONAL_INCLUDE_DIRS += -I.. -I../../../Libraries/CatalogTaskUI

t_ProgressWindow_OBJC_FILES = t_ProgressWindow.m OnDemandController.m BWProgressPanel.m BWProgressRow.m
t_ProgressWindow_TOOL_LIBS += -lgnustep-gui

# OnDemand leaves memory management to ARC; the shared window and the test
# framework do it by hand.
../OnDemandController.m_FILE_FLAGS = -fobjc-arc -fobjc-arc-exceptions

ifeq ($(shell uname -s),NextBSD)
ADDITIONAL_LDFLAGS += -L/usr/lib/system -lsystem_dispatch
else
ADDITIONAL_LDFLAGS += -ldispatch
endif
ADDITIONAL_LDFLAGS += -L/System/Library/Frameworks/PackageManager.framework/Versions/1 -lPackageManager
ADDITIONAL_LDFLAGS += -Wl,-rpath,/System/Library/Frameworks/PackageManager.framework/Versions/1

include $(GNUSTEP_MAKEFILES)/test-tool.make

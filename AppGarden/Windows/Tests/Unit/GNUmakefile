#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Unit tests for the Windows programs in AppGarden and their icons, headless,
# no network. Build with "gmake", then run each ./obj/t_*.
#
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_AGWindowsCatalog t_AGWindowsIcons

# As a system folder, because its header compares signed with unsigned numbers.
ADDITIONAL_CPPFLAGS += -isystem $(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -fobjc-arc
# The macros of the header release by hand.
t_AGWindowsCatalog.m_FILE_FLAGS += -fno-objc-arc
t_AGWindowsIcons.m_FILE_FLAGS += -fno-objc-arc

include ../../bottler.make
vpath AG%.m ../.. ../../../Models
ADDITIONAL_INCLUDE_DIRS += -I../.. -I../../../Models

t_AGWindowsCatalog_OBJC_FILES = t_AGWindowsCatalog.m AGWindowsCatalog.m AGWindowsApp.m \
  AGWindowsIcons.m \
  AGApp.m AGAuthor.m AGLink.m AGCatalog.m AGCategoryNames.m AGSearchIndex.m AGDownloadResolver.m \
  $(AG_BOTTLER_FILES)
t_AGWindowsCatalog_TOOL_LIBS += $(AG_BOTTLER_LIBS)
t_AGWindowsIcons_OBJC_FILES = t_AGWindowsIcons.m AGWindowsIcons.m $(AG_BOTTLER_FILES)
t_AGWindowsIcons_TOOL_LIBS += $(AG_BOTTLER_LIBS)

include $(GNUSTEP_MAKEFILES)/test-tool.make

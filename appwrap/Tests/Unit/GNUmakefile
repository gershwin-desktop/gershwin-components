# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Headless unit tests for appwrap: reading desktop entries, cleaning names
# and Exec lines, and the bundle it writes (launcher script and Info.plist).
# Build with "gmake", then run ./obj/t_DesktopEntry and ./obj/t_BundleWriter.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_DesktopEntry t_BundleWriter

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

t_DesktopEntry_OBJC_FILES = t_DesktopEntry.m ../../DesktopFileParser.m ../../GWUtils.m
t_BundleWriter_OBJC_FILES = t_BundleWriter.m ../../GWBundleCreator.m ../../GWDocumentIcon.m \
	../../DesktopFileParser.m ../../GWUtils.m
# GWUtils can show an alert and GWDocumentIcon draws; neither happens here.
ADDITIONAL_TOOL_LIBS += -lgnustep-gui

include $(GNUSTEP_MAKEFILES)/test-tool.make

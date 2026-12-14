# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Headless unit tests for make_appimage: which libraries stay out of an
# AppImage, how ld.so.conf and the AppDir are read, and how AppRun reads
# its AppRun.plist.  Build with "gmake", then run ./obj/t_LibraryChoice and
# ./obj/t_AppRunPlist.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_LibraryChoice t_AppRunPlist

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

# make_appimage is ARC; the tests are not, because the ObjectTesting macros
# retain and release explicitly.
LIB_SOURCES = ../../LibraryResolver.m ../../LibraryDeployer.m
$(foreach f,$(LIB_SOURCES),$(eval $(f)_FILE_FLAGS += -fobjc-arc))
t_LibraryChoice_OBJC_FILES = t_LibraryChoice.m $(LIB_SOURCES)
# Includes AppRun.c, the static launcher, to reach its plist reader.
t_AppRunPlist_OBJC_FILES = t_AppRunPlist.m

include $(GNUSTEP_MAKEFILES)/test-tool.make

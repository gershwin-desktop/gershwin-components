# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

FRAMEWORK_NAME = PreferencePanes
ifeq ($(shell uname -s),Darwin)
FRAMEWORK_NAME = GSPreferencePanes
endif
VERSION = 1.0.0

$(FRAMEWORK_NAME)_OBJC_FILES = NSPreferencePane.m
$(FRAMEWORK_NAME)_HEADER_FILES = PreferencePanes.h NSPreferencePane.h
$(FRAMEWORK_NAME)_CURRENT_VERSION_NAME = 1
$(FRAMEWORK_NAME)_LIBRARIES_DEPEND_UPON = -lgnustep-gui
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-unused-parameter -Wno-import

include $(GNUSTEP_MAKEFILES)/framework.make

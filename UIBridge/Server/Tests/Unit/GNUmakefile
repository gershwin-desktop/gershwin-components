# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Headless unit tests for the UIBridge server: searching the widget tree an
# application reports, the change events of the watch loop and which X
# windows count as application windows.  Build with "gmake", then run
# ./obj/t_UITree.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_UITree

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Werror -Wno-import

X11_CFLAGS := $(shell pkg-config --cflags x11 2>/dev/null)
X11_LIBS := $(shell pkg-config --libs x11 2>/dev/null)
ifeq ($(strip $(X11_LIBS)),)
X11_LIBS := -lX11
endif
ADDITIONAL_INCLUDE_DIRS += $(X11_CFLAGS)

t_UITree_OBJC_FILES = t_UITree.m ../../UITree.m ../../X11Support.m
# X11Support links libX11 and AppKit's geometry; no display is opened.
t_UITree_TOOL_LIBS += $(X11_LIBS) -lgnustep-gui

include $(GNUSTEP_MAKEFILES)/test-tool.make

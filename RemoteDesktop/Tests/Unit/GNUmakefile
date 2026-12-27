# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Unit tests for the keys the VNC and RDP viewers send, for loading the
# libraries of the two protocols and for the windows of a connection.  Build
# with "gmake", then run each ./obj/t_*, t_ConnectionWindow and
# t_LoginPanel with DISPLAY set to a private X server.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_VNCKeys t_RDPKeys t_VNCLibrary t_RDPLibrary t_ConnectionWindow \
	t_LoginPanel

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../.. $(shell pkg-config --cflags x11 2>/dev/null)
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

t_VNCKeys_OBJC_FILES = t_VNCKeys.m ../../VNCKeys.m
t_RDPKeys_OBJC_FILES = t_RDPKeys.m ../../RDPKeys.m
t_VNCLibrary_OBJC_FILES = t_VNCLibrary.m ../../VNCLibrary.m ../../RDLibrary.m
t_VNCLibrary_C_FILES = VNCLayout.c
t_RDPLibrary_OBJC_FILES = t_RDPLibrary.m ../../RDPLibrary.m ../../RDLibrary.m
t_RDPLibrary_C_FILES = RDPLayout.c
WINDOW_SOURCES = \
	../../RDPWindow.m ../../RDPClient.m ../../RDPKeys.m ../../RDPLibrary.m \
	../../VNCWindow.m ../../VNCClient.m ../../VNCKeys.m ../../VNCLibrary.m \
	../../RDLibrary.m ../../RDLoginPanel.m
t_ConnectionWindow_OBJC_FILES = t_ConnectionWindow.m $(WINDOW_SOURCES)
t_LoginPanel_OBJC_FILES = t_LoginPanel.m $(WINDOW_SOURCES)
t_LoginPanel_TOOL_LIBS += -lgnustep-gui
t_ConnectionWindow_TOOL_LIBS += -lgnustep-gui

# Only to compare our declarations with the real ones, where there are any
VNCLayout.c_FILE_FLAGS += $(shell pkg-config --cflags libvncclient 2>/dev/null)
RDPLayout.c_FILE_FLAGS += $(shell pkg-config --cflags freerdp3 2>/dev/null || pkg-config --cflags freerdp2 2>/dev/null)

# dlopen is part of libc on the BSDs
ifeq ($(shell uname -s),Linux)
ADDITIONAL_TOOL_LIBS += -ldl
endif

include $(GNUSTEP_MAKEFILES)/test-tool.make

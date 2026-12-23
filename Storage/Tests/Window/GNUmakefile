# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Storage's window at a scale factor of 2: its minimum and a frame kept
# from a run at another scale; and the path above the list.  Needs an X
# server: build with "gmake", then run each ./obj/t_* tool with DISPLAY set
# to a private Xvfb.

include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_WindowScale t_PathBar

CORE = ../../Sources/Core
MODEL = ../../Sources/Model
UI = ../../Sources/UI

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../.. -I$(CORE) -I$(MODEL) -I$(UI) -I../../../Tests
ADDITIONAL_OBJCFLAGS += -Wall
ADDITIONAL_CFLAGS += -Wall -std=gnu11 -pthread
ADDITIONAL_LDFLAGS += -pthread
ADDITIONAL_TOOL_LIBS += -lm

# The window is built with ARC as it is in the application; the test tool
# is not, because the ObjectTesting macros retain and release explicitly.
WINDOW_OBJC = \
	$(MODEL)/STFormat.m \
	$(MODEL)/STTrash.m \
	$(MODEL)/STScanModel.m \
	$(UI)/STAppearance.m \
	$(UI)/STCells.m \
	$(UI)/STKindsView.m \
	$(UI)/STTreemapView.m \
	$(UI)/STDisksLayout.m \
	$(UI)/STDisksView.m \
	$(UI)/STWorkspace.m \
	$(UI)/STMainWindow.m \
	$(UI)/STWindowController.m
$(foreach f,$(WINDOW_OBJC),$(eval $(f)_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions))

t_WindowScale_OBJC_FILES = t_WindowScale.m $(UI)/STMainWindow.m
t_WindowScale_TOOL_LIBS += -lgnustep-gui

t_PathBar_OBJC_FILES = t_PathBar.m $(WINDOW_OBJC)
t_PathBar_C_FILES = $(CORE)/STScan.c $(CORE)/STTreemap.c $(CORE)/STKind.c $(CORE)/STVolumes.c \
	$(CORE)/STBar.c $(CORE)/STLayout.c
t_PathBar_TOOL_LIBS += -lgnustep-gui

include $(GNUSTEP_MAKEFILES)/test-tool.make

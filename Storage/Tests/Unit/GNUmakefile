# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Headless unit tests for Storage's scanner, treemap, disks, bars, model
# and the layout of the disks page.
# Build with "gmake", then run each ./obj/t_* tool.

include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Scan t_ScanCancel t_TreeRemove t_Treemap t_TreemapHit t_Volumes t_Format t_Bar t_DisksLayout t_Layout

CORE = ../../Sources/Core
MODEL = ../../Sources/Model
UI = ../../Sources/UI

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I$(CORE) -I$(MODEL) -I$(UI) -I../..
ADDITIONAL_OBJCFLAGS += -Wall
ADDITIONAL_CFLAGS += -Wall -std=gnu11 -pthread
ADDITIONAL_LDFLAGS += -pthread
ADDITIONAL_TOOL_LIBS += -lm

# The model is built with ARC as it is in the application; the test tools
# are not, because the ObjectTesting macros retain and release explicitly.
# The flags are keyed by the path each file is listed with.
ARCFLAGS = -DGS_WITH_ARC=1 -fobjc-arc -fobjc-arc-exceptions
$(MODEL)/STFormat.m_FILE_FLAGS += $(ARCFLAGS)
$(MODEL)/STTrash.m_FILE_FLAGS += $(ARCFLAGS)

t_Scan_OBJC_FILES = t_Scan.m
t_Scan_C_FILES = $(CORE)/STScan.c

t_ScanCancel_OBJC_FILES = t_ScanCancel.m
t_ScanCancel_C_FILES = $(CORE)/STScan.c

t_TreeRemove_OBJC_FILES = t_TreeRemove.m $(MODEL)/STTrash.m $(MODEL)/STFormat.m
t_TreeRemove_C_FILES = $(CORE)/STScan.c

t_Treemap_OBJC_FILES = t_Treemap.m
t_Treemap_C_FILES = $(CORE)/STScan.c $(CORE)/STTreemap.c $(CORE)/STKind.c

t_TreemapHit_OBJC_FILES = t_TreemapHit.m
t_TreemapHit_C_FILES = $(CORE)/STScan.c $(CORE)/STTreemap.c $(CORE)/STKind.c

t_Volumes_OBJC_FILES = t_Volumes.m
t_Volumes_C_FILES = $(CORE)/STVolumes.c

t_Format_OBJC_FILES = t_Format.m $(MODEL)/STFormat.m
t_Format_C_FILES = $(CORE)/STKind.c

t_Bar_OBJC_FILES = t_Bar.m
t_Bar_C_FILES = $(CORE)/STBar.c

# The disks page's geometry only; it reads the metrics but draws nothing,
# so it needs no display.
t_DisksLayout_OBJC_FILES = t_DisksLayout.m $(UI)/STDisksLayout.m

t_Layout_OBJC_FILES = t_Layout.m
t_Layout_C_FILES = $(CORE)/STLayout.c

include $(GNUSTEP_MAKEFILES)/test-tool.make

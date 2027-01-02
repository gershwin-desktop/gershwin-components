# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Slide t_Catalog t_Extent t_Grid t_Window

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../Application -I../../Keyboard -I../Application/derived
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-import

t_Slide_OBJC_FILES = t_Slide.m ../Application/SPSlide.m
t_Slide_TOOL_LIBS += -lgnustep-gui

t_Catalog_OBJC_FILES = t_Catalog.m ../Application/SPCatalog.m
t_Catalog_TOOL_LIBS += -lgnustep-gui

t_Extent_OBJC_FILES = t_Extent.m ../Application/SPExtent.m
t_Extent_TOOL_LIBS += -lgnustep-gui

t_Grid_OBJC_FILES = t_Grid.m ../Application/SPGridView.m \
	../Application/SPCatalog.m ../Application/SPPane.m
t_Grid_TOOL_LIBS += -lgnustep-gui -lPreferencePanes

t_Window_OBJC_FILES = t_Window.m ../Application/SPWindow.m \
	../Application/SPSlide.m
t_Window_TOOL_LIBS += -lgnustep-gui

include $(GNUSTEP_MAKEFILES)/test-tool.make

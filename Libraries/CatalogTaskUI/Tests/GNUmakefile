include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_CachedDownload t_FilterField t_IconLoader t_ListCell t_LogWindow t_ProgressBytes t_ProgressPanel

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Wno-unused-parameter

# The sources of this tree are compiled in, not an installed library. They
# are named without their directory and found through vpath: with a "../"
# path each object would be written outside obj/, where "make clean" never
# removes it.
vpath %.m .. ../../../SoundLibrary/Tests/Support
ADDITIONAL_INCLUDE_DIRS += -I.. -I../../../SoundLibrary/Tests/Support

# Linked without the GUI library: the download must work without a display.
t_CachedDownload_OBJC_FILES = t_CachedDownload.m BWCachedDownload.m BWToolPath.m \
	TestHTTPServer.m

t_FilterField_OBJC_FILES = t_FilterField.m BWFilterField.m
t_FilterField_TOOL_LIBS += -lgnustep-gui

t_IconLoader_OBJC_FILES = t_IconLoader.m BWIconLoader.m BWCachedDownload.m \
	BWToolPath.m TestHTTPServer.m
t_IconLoader_TOOL_LIBS += -lgnustep-gui

t_ListCell_OBJC_FILES = t_ListCell.m BWListCell.m
t_ListCell_TOOL_LIBS += -lgnustep-gui

t_LogWindow_OBJC_FILES = t_LogWindow.m BWLogWindowController.m
t_LogWindow_TOOL_LIBS += -lgnustep-gui

t_ProgressPanel_OBJC_FILES = t_ProgressPanel.m BWProgressPanel.m BWProgressRow.m
t_ProgressPanel_TOOL_LIBS += -lgnustep-gui

t_ProgressBytes_OBJC_FILES = t_ProgressBytes.m BWProgressEstimate.m

include $(GNUSTEP_MAKEFILES)/test-tool.make

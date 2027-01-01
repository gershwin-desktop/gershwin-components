#
# Unit tests for the window with the list of Windows programs, without the
# Internet. t_ListWindow opens the window, so set DISPLAY to a private Xvfb.
# show_list is no test: it opens the window with the real list, to look at it.
# Build with "gmake", then run each ./obj/t_* tool here.
#
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_ListFilter t_ListNames t_ProgramDescriptions t_ListWindow t_DownloadSize show_list

# As a system folder, because its header compares signed with unsigned numbers.
ADDITIONAL_CPPFLAGS += -isystem $(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_OBJCFLAGS += -Wall -Wextra

# Sources are named without their directory and found through vpath: with a
# "../../" path each object would be written outside obj/, where "make clean"
# never removes it.
vpath %.m ../.. ../../../Libraries/CatalogTaskUI
ADDITIONAL_INCLUDE_DIRS += -I../.. -I../../../Libraries/CatalogTaskUI

CATALOG_FILES = BTCatalog.m BTYAMLReader.m BTZipFile.m
CATALOG_LIBS = -lsqlite3 -lz -lcrypto

t_ListFilter_OBJC_FILES = t_ListFilter.m BTListFilter.m $(CATALOG_FILES)
t_ListFilter_TOOL_LIBS += $(CATALOG_LIBS)

t_ListNames_OBJC_FILES = t_ListNames.m BTListNames.m $(CATALOG_FILES)
t_ListNames_TOOL_LIBS += $(CATALOG_LIBS)

STORE_FILES = BTCatalogStore.m BTDownload.m BTLog.m BTFolderLock.m BTManifest.m BWCachedDownload.m BWToolPath.m \
	BTNativePrograms.m BTProgramDescriptions.m $(CATALOG_FILES)
WINDOW_FILES = BTListController.m BTListFilter.m BTListNames.m BWFilterField.m BWListCell.m BTSizeLookup.m BTDownloadSize.m $(STORE_FILES)

t_DownloadSize_OBJC_FILES = t_DownloadSize.m BTDownloadSize.m BTSizeLookup.m $(CATALOG_FILES)
t_DownloadSize_TOOL_LIBS += $(CATALOG_LIBS)

t_ProgramDescriptions_OBJC_FILES = t_ProgramDescriptions.m BTTestStore.m $(STORE_FILES)
t_ProgramDescriptions_TOOL_LIBS += $(CATALOG_LIBS)

t_ListWindow_OBJC_FILES = t_ListWindow.m BTTestStore.m $(WINDOW_FILES)
t_ListWindow_TOOL_LIBS += -lgnustep-gui $(CATALOG_LIBS)

show_list_OBJC_FILES = show_list.m $(WINDOW_FILES)
show_list_TOOL_LIBS += -lgnustep-gui $(CATALOG_LIBS)

include $(GNUSTEP_MAKEFILES)/test-tool.make

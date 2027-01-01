#
# Headless unit tests for the menus of Windows programs in the desktop's menu
# bar, without Wine and without Menu.  Build with "gmake", then run each
# ./obj/t_* tool here.
#
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_MenuTitle t_MenuAnswer t_MenuStream t_MenuBridge t_WindowsMenuFiles

# As a system folder, because its header compares signed with unsigned numbers.
ADDITIONAL_CPPFLAGS += -isystem $(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_OBJCFLAGS += -Wall -Wextra

# Without a directory, so that the objects land in obj/.
vpath %.m ../../Launcher ../..
ADDITIONAL_INCLUDE_DIRS += -I../../Launcher -I../.. -I../Engine

t_MenuTitle_OBJC_FILES = t_MenuTitle.m BTMenuTitle.m

t_MenuAnswer_OBJC_FILES = t_MenuAnswer.m BTMenuAnswer.m BTMenuTitle.m

t_MenuStream_OBJC_FILES = t_MenuStream.m BTMenuStream.m BTMenuAnswer.m BTMenuTitle.m

# Everything but BTWindowProcess, which asks an X server.
t_MenuBridge_OBJC_FILES = t_MenuBridge.m BTMenuBridge.m BTMenuHelper.m BTMenuWindow.m BTMenuStream.m \
	BTMenuAnswer.m BTMenuTitle.m BTPrefix.m BTLog.m BTRegistryText.m BTWineLinks.m

t_WindowsMenuFiles_OBJC_FILES = t_WindowsMenuFiles.m
t_WindowsMenuFiles_TOOL_LIBS += -lcrypto

include $(GNUSTEP_MAKEFILES)/test-tool.make

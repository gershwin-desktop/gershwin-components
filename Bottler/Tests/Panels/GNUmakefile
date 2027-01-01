#
# Headless unit tests for the file panels of Windows programs, without Wine
# and without a panel server.  Build with "gmake", then run ./obj/t_PanelExchange.
#
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_PanelExchange

# As a system folder, because its header compares signed with unsigned numbers.
ADDITIONAL_CPPFLAGS += -isystem $(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_OBJCFLAGS += -Wall -Wextra

vpath %.m ../../WindowsPanels ../../Launcher
ADDITIONAL_INCLUDE_DIRS += -I../../WindowsPanels

t_PanelExchange_OBJC_FILES = t_PanelExchange.m BTPanelExchange.m BTMenuTitle.m

include $(GNUSTEP_MAKEFILES)/test-tool.make

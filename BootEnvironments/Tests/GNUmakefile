include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_BEBectlList t_BEUpdateSettings

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-unused-parameter

t_BEBectlList_OBJC_FILES = t_BEBectlList.m ../BEBectlList.m
t_BEUpdateSettings_OBJC_FILES = t_BEUpdateSettings.m ../BEUpdateSettings.m

include $(GNUSTEP_MAKEFILES)/test-tool.make

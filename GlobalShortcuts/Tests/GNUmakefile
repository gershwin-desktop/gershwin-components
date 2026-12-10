include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_GSKeyComboFormatting t_GSShortcutActions

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Wno-unused-parameter

t_GSKeyComboFormatting_OBJC_FILES = t_GSKeyComboFormatting.m ../GSKeyComboFormatting.m
t_GSShortcutActions_OBJC_FILES = t_GSShortcutActions.m ../GSShortcutActions.m

include $(GNUSTEP_MAKEFILES)/test-tool.make

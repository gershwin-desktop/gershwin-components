include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_SystemDefaults

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Wno-unused-parameter

t_SystemDefaults_OBJC_FILES = t_SystemDefaults.m ../SystemDefaults.m
../SystemDefaults.m_FILE_FLAGS += -fobjc-arc

include $(GNUSTEP_MAKEFILES)/test-tool.make

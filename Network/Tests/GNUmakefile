include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_NetworkHelperValidation

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-unused-parameter
ADDITIONAL_CFLAGS += -Wall -Wextra -Werror

t_NetworkHelperValidation_OBJC_FILES = t_NetworkHelperValidation.m
t_NetworkHelperValidation_C_FILES = ../NetworkHelperValidation.c

include $(GNUSTEP_MAKEFILES)/test-tool.make

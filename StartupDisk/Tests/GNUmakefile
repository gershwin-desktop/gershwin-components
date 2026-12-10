include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_EfibootValidation

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-unused-parameter
ADDITIONAL_CFLAGS += -Wall -Wextra -Werror

t_EfibootValidation_OBJC_FILES = t_EfibootValidation.m
t_EfibootValidation_C_FILES = ../EfibootValidation.c

include $(GNUSTEP_MAKEFILES)/test-tool.make

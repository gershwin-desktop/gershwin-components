include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_NetworkHelperValidation t_NextBSDNetworkText t_NetworkAccessPoint

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-unused-parameter
ADDITIONAL_CFLAGS += -Wall -Wextra -Werror

t_NetworkHelperValidation_OBJC_FILES = t_NetworkHelperValidation.m
t_NetworkHelperValidation_C_FILES = ../NetworkHelperValidation.c

t_NextBSDNetworkText_OBJC_FILES = t_NextBSDNetworkText.m ../NextBSDNetworkText.m

t_NetworkAccessPoint_OBJC_FILES = t_NetworkAccessPoint.m ../NetworkAccessPointSettings.m

include $(GNUSTEP_MAKEFILES)/test-tool.make

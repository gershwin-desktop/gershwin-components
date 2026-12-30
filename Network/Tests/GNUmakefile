include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_NetworkHelperValidation t_NextBSDNetworkText t_NetworkAccessPoint \
	t_NativeBSDBackend

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-unused-parameter
ADDITIONAL_CFLAGS += -Wall -Wextra -Werror

t_NetworkHelperValidation_OBJC_FILES = t_NetworkHelperValidation.m
t_NetworkHelperValidation_C_FILES = ../NetworkHelperValidation.c

t_NextBSDNetworkText_OBJC_FILES = t_NextBSDNetworkText.m ../NextBSDNetworkText.m

t_NetworkAccessPoint_OBJC_FILES = t_NetworkAccessPoint.m ../NetworkAccessPointSettings.m

t_NativeBSDBackend_OBJC_FILES = t_NativeBSDBackend.m ../NativeBSDBackend.m ../BSDBackend.m \
	../NetworkModels.m
t_NativeBSDBackend_C_FILES = ../bsd-wlan.c
# NetworkModels.m has icons, BSDBackend.m uses the main queue
t_NativeBSDBackend_TOOL_LIBS += -lgnustep-gui -ldispatch

include $(GNUSTEP_MAKEFILES)/test-tool.make

#
# Headless unit tests for the registries of layers, without Wine.  Build with
# "gmake", then run ./obj/t_Registry here.
#
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_Registry

# As a system folder, because its header compares signed with unsigned numbers.
ADDITIONAL_CPPFLAGS += -isystem $(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../../Layers/Registry
ADDITIONAL_OBJCFLAGS += -Wall -Wextra
ADDITIONAL_CFLAGS += -Wall -Wextra

t_Registry_OBJC_FILES = t_Registry.m
t_Registry_C_FILES = ../../Layers/Registry/registry.c

include $(GNUSTEP_MAKEFILES)/test-tool.make

# Objects of the sources two folders up land here, outside obj.
after-clean::
	rm -f *.c.o *.c.d

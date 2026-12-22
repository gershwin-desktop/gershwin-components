include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

# The program every application Bottler makes gets a copy of.  It is a
# resource of Bottler and not installed as a tool of its own.
TOOL_NAME = BottlerLauncher

vpath %.m .. ../../Libraries/CatalogTaskUI
ADDITIONAL_INCLUDE_DIRS += -I.. -I../../Libraries/CatalogTaskUI
ADDITIONAL_OBJCFLAGS += -Wall -Wextra

BottlerLauncher_OBJC_FILES = \
	main.m \
	BTDesktopRequests.m \
	BTLaunchArguments.m \
	BTPrefix.m \
	BTRegistryText.m \
	BTWineLinks.m \
	BTWineStore.m \
	BTDownload.m \
	BWToolPath.m
BottlerLauncher_TOOL_LIBS += -lcrypto -lm

include $(GNUSTEP_MAKEFILES)/tool.make

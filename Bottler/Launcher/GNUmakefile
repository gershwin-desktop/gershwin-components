include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

# The program every application Bottler makes gets a copy of.  It is a
# resource of Bottler and not installed as a tool of its own.
TOOL_NAME = BottlerLauncher

vpath %.m .. ../../Libraries/CatalogTaskUI
vpath %.c ../Layers/Registry
ADDITIONAL_INCLUDE_DIRS += -I.. -I../Layers/Registry -I../../Libraries/CatalogTaskUI
ADDITIONAL_OBJCFLAGS += -Wall -Wextra

BottlerLauncher_OBJC_FILES = \
	main.m \
	BTAdministrator.m \
	BTDesktopRequests.m \
	BTLaunchArguments.m \
	BTMenuAnswer.m \
	BTMenuBridge.m \
	BTMenuHelper.m \
	BTMenuStream.m \
	BTMenuTitle.m \
	BTMenuWindow.m \
	BTWindowProcess.m \
	BTLayeredPrefix.m \
	BTLinuxLayer.m \
	BTLayerFiles.m \
	BTLayeredStore.m \
	BTPrefix.m \
	BTLog.m \
	BTRegistryText.m \
	BTWineLinks.m \
	BTWineStore.m \
	BTDownload.m \
	BTFolderLock.m \
	BWToolPath.m
BottlerLauncher_C_FILES = registry.c
BottlerLauncher_TOOL_LIBS += -lcrypto -lm -lX11
# Where NextBSD keeps X11.
ifneq ($(wildcard /usr/X11/lib),)
 ADDITIONAL_LIB_DIRS += -L/usr/X11/lib
endif

include $(GNUSTEP_MAKEFILES)/tool.make

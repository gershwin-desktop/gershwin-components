# sudo drops GNUSTEP_MAKEFILES and the PATH to the GNUstep tools.
ifeq ($(GNUSTEP_MAKEFILES),)
 export PATH := $(PATH):/System/Library/Tools
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := /System/Library/Makefiles
endif
export GNUSTEP_MAKEFILES
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

APP_NAME = Todo

Todo_OBJC_FILES = \
	main.m \
	TDTask.m \
	TDList.m \
	TDMarkdownCodec.m \
	TDLineMerge.m \
	TDURLConnectionTransport.m \
	TDGistClient.m \
	TDPreferences.m \
	TDStore.m \
	TDTexture.m \
	TDTaskTitleCell.m \
	TDSidebarTableView.m \
	TDTaskOutlineView.m \
	TDMainWindowController.m \
	TDPreferencesWindowController.m \
	TDAppDelegate.m

Todo_APPLICATION_ICON = Todo.png
Todo_RESOURCE_FILES = Todo.png

ADDITIONAL_OBJCFLAGS += -Wall -Wno-deprecated

Todo_LANGUAGES = English Japanese
Todo_LOCALIZED_RESOURCE_FILES = Localizable.strings

include $(GNUSTEP_MAKEFILES)/application.make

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

LIBRARY_NAME = libPaneTabs
VERSION = 1.0

# The panes made of tabs (Display, Keyboard) are loaded into one process, so
# the class they share must come from a library: two bundles with a copy each
# would define it twice.
libPaneTabs_OBJC_FILES = TabbedPane.m
libPaneTabs_HEADER_FILES = TabbedPane.h
libPaneTabs_HEADER_FILES_INSTALL_DIR = PaneTabs
libPaneTabs_LIBRARIES_DEPEND_UPON += -lPreferencePanes $(GUI_LIBS) $(FND_LIBS) $(OBJC_LIBS) $(SYSTEM_LIBS)

libPaneTabs_OBJCFLAGS += -Wall -Wextra -Werror

include $(GNUSTEP_MAKEFILES)/library.make

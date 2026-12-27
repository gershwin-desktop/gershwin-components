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

GNUSTEP_SYSTEM_APPS := $(GNUSTEP_SYSTEM_APPS)/Utilities
GNUSTEP_LOCAL_APPS := $(GNUSTEP_LOCAL_APPS)/Utilities

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

APP_NAME = RemoteDesktop
PACKAGE_NAME = RemoteDesktop
VERSION = 0.1

RemoteDesktop_PRINCIPAL_CLASS = NSApplication
RemoteDesktop_APPLICATION_ICON = RemoteDesktop.icns

RemoteDesktop_HEADER_FILES = \
	RemoteDesktop.h \
	VNCClient.h \
	VNCWindow.h \
	VNCKeys.h \
	RDPKeys.h \
	RDPClient.h \
	RDLibrary.h \
	RDLoginPanel.h \
	VNCLibrary.h \
	VNCLibraryTypes.h \
	RDPLibrary.h \
	RDPLibraryTypes.h \
	RDPWindow.h

RemoteDesktop_OBJC_FILES = \
	Main.m \
	RemoteDesktop.m \
	VNCClient.m \
	VNCWindow.m \
	VNCKeys.m \
	RDPKeys.m \
	RDPClient.m \
	RDLibrary.m \
	RDLoginPanel.m \
	VNCLibrary.m \
	RDPLibrary.m \
	RDPWindow.m

RemoteDesktop_RESOURCE_FILES = \
	RemoteDesktop.icns \
	Dependencies-VNC.plist \
	Dependencies-RDP.plist

RemoteDesktop_LOCALIZED_RESOURCE_FILES =

# libvncclient and FreeRDP are loaded when a connection needs them, so neither
# is needed for building. dlopen is part of libc on the BSDs.
ifeq ($(shell uname -s),Linux)
RemoteDesktop_GUI_LIBS += -ldl
endif

# Common compiler flags
RemoteDesktop_CPPFLAGS += -Wall

# Link against GNUstep libraries
RemoteDesktop_GUI_LIBS += -lgnustep-gui -lgnustep-base

include $(GNUSTEP_MAKEFILES)/application.make

before-install::
	mkdir -p $(GNUSTEP_APPS)

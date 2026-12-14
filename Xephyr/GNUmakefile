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

APP_NAME = Xephyr
PACKAGE_NAME = Xephyr
Xephyr_PRINCIPAL_CLASS = NSApplication
Xephyr_APPLICATION_ICON = Xephyr.png

Xephyr_RESOURCE_FILES = \
	Resources/Xephyr.png

Xephyr_LOCALIZED_RESOURCE_FILES = \
	Localizable.strings

Xephyr_LANGUAGES = English German Japanese

Xephyr_HEADER_FILES = \
	XLController.h \
	XLXephyr.h

Xephyr_OBJC_FILES = \
	main.m \
	XLController.m \
	XLXephyr.m

ADDITIONAL_OBJCFLAGS += -Wall

include $(GNUSTEP_MAKEFILES)/application.make

before-install::
	mkdir -p $(GNUSTEP_APPS)

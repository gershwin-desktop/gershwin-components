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

BUNDLE_NAME = BuildMonitor
BUNDLE_EXTENSION = .gsmenuextra

BuildMonitor_PRINCIPAL_CLASS = BuildMonitorExtra
BuildMonitor_OBJC_FILES = BuildMonitorExtra.m

ADDITIONAL_OBJCFLAGS += -I../.. -fobjc-arc

include $(GNUSTEP_MAKEFILES)/bundle.make


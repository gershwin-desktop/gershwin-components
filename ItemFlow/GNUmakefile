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

FRAMEWORK_NAME = ItemFlow
VERSION = 1.0.0

ItemFlow_HEADER_FILES = ItemFlowView.h ItemFlowGeometry.h ItemFlow.h
ItemFlow_OBJC_FILES = ItemFlowView.m ItemFlowGeometry.m
ItemFlow_FRAMEWORKS_DEPEND_UPON = AppKit Foundation

# OpenGL support
ADDITIONAL_OBJCFLAGS += -fobjc-arc -fobjc-arc-exceptions
ADDITIONAL_LDFLAGS += -lGL -lGLU -lX11 -lXext

include $(GNUSTEP_MAKEFILES)/framework.make


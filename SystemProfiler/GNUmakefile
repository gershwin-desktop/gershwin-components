# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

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

GNUSTEP_SYSTEM_APPS := $(GNUSTEP_SYSTEM_APPS)/Utilities
GNUSTEP_LOCAL_APPS := $(GNUSTEP_LOCAL_APPS)/Utilities

APP_NAME = SystemProfiler
VERSION = 1.0

SystemProfiler_OBJC_FILES = \
	main.m \
	SystemInfo.m \
	SPToolOutput.m \
	SystemProfilerController.m \
	../Energy/EnergyPMSet.m

SystemProfiler_RESOURCE_FILES = SystemProfiler.png

SystemProfiler_HEADERS = \
	AppearanceMetrics.h \
	SystemInfo.h \
	SPToolOutput.h \
	SystemProfilerController.h

SystemProfiler_INFO_PLIST = SystemProfilerInfo.plist

SystemProfiler_OBJCFLAGS = -Wall -O2 -Wno-protocol
SystemProfiler_LDFLAGS = -lgnustep-base -lgnustep-gui -ldispatch -Wl,-rpath,/System/Library/Libraries

# Enable ARC for implementation files in this target
SystemInfo.m_FILE_FLAGS += -DGS_WITH_ARC=1 -fobjc-arc -fobjc-arc-exceptions
SPToolOutput.m_FILE_FLAGS += -DGS_WITH_ARC=1 -fobjc-arc -fobjc-arc-exceptions
SystemProfilerController.m_FILE_FLAGS += -DGS_WITH_ARC=1 -fobjc-arc -fobjc-arc-exceptions
main.m_FILE_FLAGS += -DGS_WITH_ARC=1 -fobjc-arc -fobjc-arc-exceptions
../Energy/EnergyPMSet.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

ADDITIONAL_OBJCFLAGS += -Wno-import
# The pmset parsers are shared with the Energy pane and compiled in, so the
# profiler does not wait for libEnergyBackend to be installed.
ADDITIONAL_INCLUDE_DIRS += -I../Energy

SystemProfiler_LANGUAGES = English Japanese
SystemProfiler_LOCALIZED_RESOURCE_FILES = Localizable.strings

include $(GNUSTEP_MAKEFILES)/application.make

before-install::
	mkdir -p $(GNUSTEP_APPS)


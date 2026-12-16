# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The Battery status item: the battery's charge, the power mode and
# staying awake once at lid close.  The power mode is
# libCPUGovernorBackend and the lid libEnergyBackend, both shared with the
# Energy pane, so the item and the pane never disagree.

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

BUNDLE_NAME = Battery
BUNDLE_EXTENSION = .bundle
Battery_PRINCIPAL_CLASS = BatteryStatusItem
Battery_OBJC_FILES = BatteryStatusItem.m
ICONS = battery battery-charged battery-charging battery-low battery-medium

# The tree's Energy/ first: a fresh checkout may not have installed the
# newest headers yet.
ADDITIONAL_INCLUDE_DIRS += -I../../../../Energy -I/System/Library/Headers/CPUGovernorBackend \
	-I/System/Library/Headers/EnergyBackend
Battery_BUNDLE_LIBS += -lCPUGovernorBackend -lEnergyBackend -ldispatch

SHARED_CODE = yes
STRINGS = yes

include ../Shared/Shared.make
include $(GNUSTEP_MAKEFILES)/bundle.make

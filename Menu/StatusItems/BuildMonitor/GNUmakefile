# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The build monitor status item.  It needs curl at run time (it asks the
# build service over HTTPS) and nothing else of ours.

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
BUNDLE_EXTENSION = .bundle
BuildMonitor_PRINCIPAL_CLASS = BuildMonitorStatusItem
BuildMonitor_OBJC_FILES = BuildMonitorStatusItem.m BuildMonitorRuns.m
SHARED_CODE = yes
STRINGS = yes
ICONS = build-failed build-unknown build-running build-passed

include ../Shared/Shared.make
include $(GNUSTEP_MAKEFILES)/bundle.make

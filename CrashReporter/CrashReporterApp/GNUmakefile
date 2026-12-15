# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later

include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

APP_NAME = CrashReporter

CrashReporter_OBJC_FILES = \
    CrashReporter.m CrashReporterController.m GSCrashReportText.m \
    ../Library/GSCrashConstants.m \
    ../Library/GSCrashReport.m \
    ../Library/GSCrashReporter.m \
    ../Library/GSCrashPlatformLinux.m \
    ../Library/GSCrashPlatformGeneric.m
CrashReporter_C_FILES = ../Library/gscrash_marker.c

CrashReporter_APPLICATION_ICON = CrashReporter.png
CrashReporter_RESOURCE_FILES = CrashReporter.png

ADDITIONAL_OBJCFLAGS += -fobjc-arc $(shell gnustep-config --objc-flags) -I$(CURDIR)/../Library
ADDITIONAL_CFLAGS += -I$(CURDIR)/../Library

CrashReporter_LANGUAGES = English Japanese
CrashReporter_LOCALIZED_RESOURCE_FILES = Localizable.strings

include $(GNUSTEP_MAKEFILES)/application.make

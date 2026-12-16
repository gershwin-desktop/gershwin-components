#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The stand-in programs of the A/B suite (rewrite/Menu/PLAN.md, R0.4).
# Each program is one entry in APP_NAME (GNUstep programs) or TOOL_NAME
# (command line and X11 programs); add the next one the same way.

include $(GNUSTEP_MAKEFILES)/common.make

APP_NAME = gs-client
gs-client_OBJC_FILES = gs-client/main.m
gs-client_PRINCIPAL_CLASS = NSApplication
gs-client_RESOURCE_FILES =
gs-client_APPLICATION_ICON =

TOOL_NAME = nomenu-client dbusmenu-client
nomenu-client_C_FILES = nomenu-client.c
nomenu-client_TOOL_LIBS = -lX11
dbusmenu-client_C_FILES = dbusmenu-client.c
dbusmenu-client_TOOL_LIBS = -lX11 -ldbus-1
# As in Menu/GNUmakefile: pkg-config where it exists, else the usual place.
DBUS_CFLAGS := $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
ADDITIONAL_CFLAGS += $(DBUS_CFLAGS)

ADDITIONAL_OBJCFLAGS += -fobjc-arc -fobjc-runtime=gnustep-2.0
ADDITIONAL_CFLAGS += -Wall

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/application.make
include $(GNUSTEP_MAKEFILES)/tool.make

-include GNUmakefile.postamble

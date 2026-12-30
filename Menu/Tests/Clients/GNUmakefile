#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The stand-in programs of the scenario suite and the check-*.sh scripts
# (README.md): programs whose menus and status items Menu shows.
# Each program is one entry in APP_NAME (GNUstep programs) or TOOL_NAME
# (command line and X11 programs); add the next one the same way.

include $(GNUSTEP_MAKEFILES)/common.make

APP_NAME = gs-client
gs-client_OBJC_FILES = gs-client/main.m
gs-client_PRINCIPAL_CLASS = NSApplication
gs-client_RESOURCE_FILES =
gs-client_APPLICATION_ICON =

TOOL_NAME = nomenu-client dbusmenu-client mpris-client native-player pane-client tray-client status-client
pane-client_OBJC_FILES = pane-client.m
nomenu-client_C_FILES = nomenu-client.c
nomenu-client_TOOL_LIBS = -lX11
dbusmenu-client_C_FILES = dbusmenu-client.c
dbusmenu-client_TOOL_LIBS = -lX11 -ldbus-1
# The media players: one on the session bus, one over Distributed
# Objects with the interface Player serves.
mpris-client_C_FILES = mpris-client.c
mpris-client_TOOL_LIBS = -ldbus-1
native-player_OBJC_FILES = native-player/main.m ../../../MediaRemote/GSMediaPlayer2.m
../../../MediaRemote/GSMediaPlayer2.m_FILE_FLAGS += -fno-objc-arc
native-player_INCLUDE_DIRS = -I../../../MediaRemote
# A program with status items of its own (StatusItems.bundle sends them to
# Menu); the toolkit's GUI library is linked by NSApplication use.
status-client_OBJC_FILES = status-client.m
status-client_TOOL_LIBS = -lgnustep-gui
# A freedesktop tray item (StatusNotifierItem) with a DBusMenu menu.  The
# library through pkg-config, which knows /usr/local on the BSDs.
tray-client_C_FILES = tray-client.c
tray-client_TOOL_LIBS = $(shell pkg-config --libs dbus-1 2>/dev/null || echo "-ldbus-1")
# As in Menu/GNUmakefile: pkg-config where it exists, else the usual place.
DBUS_CFLAGS := $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
ADDITIONAL_CFLAGS += $(DBUS_CFLAGS)

ADDITIONAL_OBJCFLAGS += -fobjc-arc -fobjc-runtime=gnustep-2.0
ADDITIONAL_CFLAGS += -Wall

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/application.make
include $(GNUSTEP_MAKEFILES)/tool.make

-include GNUmakefile.postamble

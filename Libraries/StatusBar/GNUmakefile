# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# libStatusBar: the documented status bar interface (NSStatusBar,
# NSStatusItem, NSStatusBarButton) on top of the toolkit's placeholder
# classes, and the host side Menu shows the items with.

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

LIBRARY_NAME = libStatusBar
VERSION = 1.0

libStatusBar_OBJC_FILES = \
	SBStatusBar.m \
	SBStatusItem.m \
	SBRemoteClient.m \
	SBRemoteHost.m

libStatusBar_HEADER_FILES = \
	StatusBar.h \
	StatusBarHost.h \
	SBRemote.h \
	SBRemoteProtocols.h

libStatusBar_HEADER_FILES_INSTALL_DIR = StatusBar
# SBStatusBar uses dispatch_once; linked here so programs that link only
# libStatusBar resolve it on systems whose linker refuses undefined
# symbols in shared libraries (FreeBSD).
libStatusBar_LIBRARIES_DEPEND_UPON = -lgnustep-gui -ldispatch $(FND_LIBS) $(OBJC_LIBS)

libStatusBar_OBJCFLAGS += -Wall -Wextra -Werror -fobjc-arc -fobjc-arc-exceptions

include $(GNUSTEP_MAKEFILES)/library.make

# StatusItems.bundle links the library above, so it is made after it.
after-all::
	@$(MAKE) -C StatusItems MAKEFLAGS= all

after-install::
	@$(MAKE) -C StatusItems MAKEFLAGS= install

after-clean::
	@$(MAKE) -C StatusItems MAKEFLAGS= clean

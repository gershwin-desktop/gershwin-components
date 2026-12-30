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

LIBRARY_NAME = libNetworkBackend
VERSION = 1.0

libNetworkBackend_OBJC_FILES = \
	../../Network/NetworkModels.m \
	../../Network/NMBackend.m \
	../../Network/BSDBackend.m \
	../../Network/NativeBSDBackend.m \
	../../Network/NextBSDNetworkBackend.m \
	../../Network/NextBSDNetworkText.m \
	../../Network/NetworkAccessPointSettings.m \
	../../Network/NetworkAccessPointPanel.m \
	../../Network/CaptivePortalDetector.m

libNetworkBackend_C_FILES = ../../Network/bsd-wlan.c

libNetworkBackend_HEADER_FILES_DIR = ../../Network
libNetworkBackend_HEADER_FILES = \
	NetworkBackend.h \
	NMBackend.h \
	BSDBackend.h \
	NativeBSDBackend.h \
	NextBSDNetworkBackend.h \
	NetworkAccessPointSettings.h \
	NetworkAccessPointPanel.h \
	CaptivePortalDetector.h

libNetworkBackend_HEADER_FILES_INSTALL_DIR = NetworkBackend
libNetworkBackend_FRAMEWORKS_DEPEND_UPON = AppKit Foundation

# CaptivePortalDetector.m calls libcurl, so this library must link against it.
# Without this the .so still builds -- shared objects may carry undefined
# symbols -- but every executable that links -lNetworkBackend then fails.
# Linux toolchains have historically tolerated this; LLD on FreeBSD/NextBSD
# enforces --no-allow-shlib-undefined and rejects it, which is what stopped
# Menu.app from building on the BSD ISOs.
CURL_LIBS := $(shell pkg-config --libs libcurl 2>/dev/null || echo -lcurl)
CURL_CFLAGS := $(shell pkg-config --cflags libcurl 2>/dev/null)

libNetworkBackend_LIBRARIES_DEPEND_UPON += $(CURL_LIBS)
ADDITIONAL_CPPFLAGS += $(CURL_CFLAGS)

include $(GNUSTEP_MAKEFILES)/library.make

# NextBSDNetworkBackend's helper: configd posts network changes with
# notify(3), whose library brings in NextBSD's own libdispatch, so they are
# read in a process of its own, never in one that runs GNUstep's libdispatch.
NETWORKBACKEND_UNAME_S := $(shell uname -s)
ifeq ($(NETWORKBACKEND_UNAME_S),NextBSD)
CTOOL_NAME = gershwin-network-change
gershwin-network-change_C_FILES = ../../Network/network-change.c
gershwin-network-change_CFLAGS += -Wall -Wextra -Werror
gershwin-network-change_TOOL_LIBS += -L/usr/lib/system -Wl,-rpath,/usr/lib/system -lnotify
include $(GNUSTEP_MAKEFILES)/ctool.make
endif

after-install::
	@rm -f $(GNUSTEP_SYSTEM_HEADERS)/NetworkBackend/NetworkController.h 2>/dev/null || true
	@rm -f $(GNUSTEP_SYSTEM_HEADERS)/NetworkBackend/NetworkPane.h 2>/dev/null || true


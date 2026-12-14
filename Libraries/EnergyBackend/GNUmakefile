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

LIBRARY_NAME = libEnergyBackend
VERSION = 1.0

# The Energy prefPane applies backlight, blanking and power settings live and
# gershwin-apply-settings applies them again at login; both go through this
# one backend so the two never use a different path or privilege for them.
# EnergyLidCloseOnce/EnergyLidBackend are the "stay awake at lid close"
# one-shot inhibitor the Battery menu extra uses; they live here for the
# same reason (Menu links -lEnergyBackend, same as it already links
# -lCPUGovernorBackend for the governor submenu).
libEnergyBackend_OBJC_FILES = \
	../../Energy/EnergyBackend.m \
	../../Energy/EnergyPMSet.m \
	../../Energy/EnergyDisplaySleepFollower.m \
	../../Energy/EnergyLidCloseOnce.m \
	../../Energy/EnergyLidBackend.m

libEnergyBackend_HEADER_FILES_DIR = ../../Energy
libEnergyBackend_HEADER_FILES = \
	EnergyBackend.h \
	EnergyPMSet.h \
	EnergyDisplaySleepFollower.h \
	EnergyLidCloseOnce.h \
	EnergyLidBackend.h

libEnergyBackend_HEADER_FILES_INSTALL_DIR = EnergyBackend
libEnergyBackend_FRAMEWORKS_DEPEND_UPON = Foundation

libEnergyBackend_OBJCFLAGS += -Wall -Wextra -Werror -fobjc-arc -fobjc-arc-exceptions

# EnergyLidBackend.m's logind/systemd-inhibit lid watcher is Linux-only
# (#if defined(__linux__) guards every dbus_* call); only that platform
# needs libdbus's headers and library.
ENERGYBACKEND_UNAME_S := $(shell uname -s)
ifeq ($(ENERGYBACKEND_UNAME_S),Linux)
DBUS_CFLAGS := $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
libEnergyBackend_OBJCFLAGS += $(DBUS_CFLAGS)
libEnergyBackend_LIBRARIES_DEPEND_UPON += -ldbus-1
endif

include $(GNUSTEP_MAKEFILES)/library.make

# EnergyDisplaySleepFollower's helper: powerd posts the display state with
# notify(3), whose library brings in NextBSD's own libdispatch, so it is read
# in a process of its own, never in one that runs GNUstep's libdispatch.
ifeq ($(ENERGYBACKEND_UNAME_S),NextBSD)
CTOOL_NAME = gershwin-display-status
gershwin-display-status_C_FILES = ../../Energy/display-status.c
gershwin-display-status_CFLAGS += -Wall -Wextra -Werror
gershwin-display-status_TOOL_LIBS += -L/usr/lib/system -Wl,-rpath,/usr/lib/system -lnotify
include $(GNUSTEP_MAKEFILES)/ctool.make
endif

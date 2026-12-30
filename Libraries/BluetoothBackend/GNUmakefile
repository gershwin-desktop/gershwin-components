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

LIBRARY_NAME = libBluetoothBackend
VERSION = 1.0

# The Bluetooth prefPane and the Bluetooth menu extra read the same stack
# through these backends, so the two never parse a tool's output
# differently or disagree about a device's battery level.
# Named without their directory and found through vpath: with a "../"
# path each object would be written outside obj/, where "make clean"
# never removes it.
vpath %.m ../../Bluetooth
libBluetoothBackend_OBJC_FILES = \
	BluetoothModels.m \
	BluetoothCommand.m \
	BluetoothBackendFactory.m \
	BlueZBackend.m \
	BlueZOutputParser.m \
	BlueZSession.m \
	NetBSDBluetoothBackend.m \
	NextBSDBluetoothBackend.m \
	NextBSDBluetoothOutputParser.m

libBluetoothBackend_HEADER_FILES_DIR = ../../Bluetooth
libBluetoothBackend_HEADER_FILES = \
	BluetoothBackend.h \
	BluetoothModels.h

libBluetoothBackend_HEADER_FILES_INSTALL_DIR = BluetoothBackend
libBluetoothBackend_FRAMEWORKS_DEPEND_UPON = Foundation
libBluetoothBackend_LIBRARIES_DEPEND_UPON += -ldispatch

# These sources use manual retain/release, as they always did in the pane.
libBluetoothBackend_OBJCFLAGS += -Wall -Wextra -Werror -O2

include $(GNUSTEP_MAKEFILES)/library.make

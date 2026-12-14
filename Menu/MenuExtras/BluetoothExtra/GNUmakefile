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

BUNDLE_NAME = Bluetooth
BUNDLE_EXTENSION = .gsmenuextra

Bluetooth_PRINCIPAL_CLASS = BluetoothExtra
Bluetooth_OBJC_FILES = BluetoothExtra.m BluetoothMenuState.m BluetoothMenuRefresher.m

# The stack is read through the Bluetooth pane's backends, so the pane and
# this extra never show a device or its battery level differently.
Bluetooth_BUNDLE_LIBS += -lBluetoothBackend -ldispatch
# Built with ARC like the rest of the desktop: these bundles hand out
# objects they created, such as the menu they build on demand, and
# without ARC every one of them would be leaked by the caller.
ADDITIONAL_OBJCFLAGS += -I../.. -I../../../Bluetooth -I/System/Library/Headers/BluetoothBackend -Wall -Wextra -fobjc-arc -fobjc-arc-exceptions

include $(GNUSTEP_MAKEFILES)/bundle.make

include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

LIBRARY_NAME = libBluetoothBackend
VERSION = 1.0

# The Bluetooth prefPane and the Bluetooth menu extra read the same stack
# through these backends, so the two never parse a tool's output
# differently or disagree about a device's battery level.
libBluetoothBackend_OBJC_FILES = \
	../../Bluetooth/BluetoothModels.m \
	../../Bluetooth/BluetoothCommand.m \
	../../Bluetooth/BluetoothBackendFactory.m \
	../../Bluetooth/BlueZBackend.m \
	../../Bluetooth/BlueZOutputParser.m \
	../../Bluetooth/BlueZSession.m \
	../../Bluetooth/NextBSDBluetoothBackend.m \
	../../Bluetooth/NextBSDBluetoothOutputParser.m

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

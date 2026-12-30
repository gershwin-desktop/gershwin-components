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

Bluetooth_OBJCFLAGS += -Wall -Wextra -Werror -O2

BUNDLE_NAME = Bluetooth
Bluetooth_OBJC_FILES = BluetoothPane.m BluetoothController.m
Bluetooth_RESOURCE_FILES = Bluetooth.png Dependencies.plist
# The backends are built into libBluetoothBackend (Libraries/), which the
# Bluetooth menu extra links too, so both read the stack the same way.
Bluetooth_BUNDLE_LIBS = -lPreferencePanes -lBluetoothBackend
Bluetooth_PRINCIPAL_CLASS = BluetoothPane
PREF_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Bundles
BUNDLE_EXTENSION = .prefPane

include $(GNUSTEP_MAKEFILES)/bundle.make

# NetBSD has no single Bluetooth command, so the pane brings one: plain C on
# the base system's libraries, because it runs as root without GNUstep's.
HELPER_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Tools
ifeq ($(shell uname -s),NetBSD)
HELPER_BIN = obj/netbsd-bluetooth

$(HELPER_BIN): netbsd-bluetooth.c
	@mkdir -p obj
	$(CC) -O2 -Wall -Wextra -Werror -o $@ netbsd-bluetooth.c -lbluetooth -lprop

all:: $(HELPER_BIN)

clean::
	rm -f $(HELPER_BIN)

install:: $(HELPER_BIN)
	mkdir -p $(DESTDIR)$(HELPER_INSTALL_DIR)
	cp $(HELPER_BIN) $(DESTDIR)$(HELPER_INSTALL_DIR)/

uninstall::
	rm -f $(DESTDIR)$(HELPER_INSTALL_DIR)/netbsd-bluetooth
endif

.PHONY: custom-install custom-uninstall

install:: custom-install

custom-install: $(BUNDLE_NAME)$(BUNDLE_EXTENSION)
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Installing $(BUNDLE_NAME) to $(DESTDIR)$(PREF_INSTALL_DIR)"; \
		mkdir -p $(DESTDIR)$(PREF_INSTALL_DIR); \
		cp -R $(BUNDLE_NAME)$(BUNDLE_EXTENSION) $(DESTDIR)$(PREF_INSTALL_DIR)/; \
	else \
		echo "Installing $(BUNDLE_NAME) to $(PREF_INSTALL_DIR)"; \
		mkdir -p $(PREF_INSTALL_DIR); \
		cp -R $(BUNDLE_NAME)$(BUNDLE_EXTENSION) $(PREF_INSTALL_DIR)/; \
	fi

uninstall:: custom-uninstall

custom-uninstall:
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Uninstalling $(BUNDLE_NAME) from $(DESTDIR)$(PREF_INSTALL_DIR)"; \
		rm -rf $(DESTDIR)$(PREF_INSTALL_DIR)/$(BUNDLE_NAME)$(BUNDLE_EXTENSION); \
	else \
		echo "Uninstalling $(BUNDLE_NAME) from $(PREF_INSTALL_DIR)"; \
		rm -rf $(PREF_INSTALL_DIR)/$(BUNDLE_NAME)$(BUNDLE_EXTENSION); \
	fi

$(BUNDLE_NAME).install.bundle.variables::
	@true

shared-instance-bundle-install::
	@true

internal-bundle-install::
	@true

.PHONY: install uninstall


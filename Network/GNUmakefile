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

BUNDLE_NAME = Network

Network_OBJC_FILES = \
	NetworkPane.m \
	NetworkController.m

Network_RESOURCE_FILES = Network.png Dependencies.plist Dependencies-AccessPoint.plist
Network_LOCALIZED_RESOURCE_FILES = Localizable.strings
Network_LANGUAGES = English German
Network_BUNDLE_LIBS = -lPreferencePanes -lNetworkBackend -lcurl
ADDITIONAL_OBJCFLAGS += -I/System/Library/Headers/NetworkBackend
Network_PRINCIPAL_CLASS = NetworkPane

# For dlopen() used to load NetworkManager library. dlopen/dlsym are in libc on
# OpenBSD and NetBSD (no libdl to link against), so only add -ldl elsewhere.
NETWORK_UNAME_S := $(shell uname -s)
ifneq ($(filter OpenBSD NetBSD,$(NETWORK_UNAME_S)),)
Network_LDFLAGS =
else
Network_LDFLAGS = -ldl
endif

PREF_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Bundles
HELPER_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Tools
BUNDLE_EXTENSION = .prefPane

# Localized text: English.lproj and Japanese.lproj
Network_LANGUAGES = English Japanese
Network_LOCALIZED_RESOURCE_FILES = Localizable.strings InfoPlist.strings

include $(GNUSTEP_MAKEFILES)/bundle.make

# Build the network-helper as a standalone C program (no GNUstep dependency)
# This allows it to run with elevated privileges without needing GNUstep libraries in the path
# bsd-wlan.c and network-helper-bsd.c are empty shells except on OpenBSD and
# NetBSD. OpenBSD has the function that makes a WPA key in libutil.
HELPER_SRC = network-helper.c network-helper-bsd.c bsd-wlan.c NetworkHelperValidation.c
HELPER_HEADERS = network-helper-bsd.h bsd-wlan.h NetworkHelperValidation.h
ifeq ($(NETWORK_UNAME_S),OpenBSD)
HELPER_LIBS = -lutil
endif
HELPER_BIN = obj/network-helper

$(HELPER_BIN): $(HELPER_SRC) $(HELPER_HEADERS)
	@mkdir -p obj
	$(CC) -O2 -Wall -Wextra -Werror -o $@ $(HELPER_SRC) $(HELPER_LIBS)

all:: $(HELPER_BIN)

clean::
	rm -f $(HELPER_BIN)

# gmake install will install the bundle in /System/Library/Bundles/Network.prefPane
# gmake uninstall will remove the bundle from /System/Library/Bundles/Network.prefPane

# Custom install target that completely overrides built-in behavior
.PHONY: custom-install custom-uninstall

install:: custom-install

custom-install: $(BUNDLE_NAME)$(BUNDLE_EXTENSION) $(HELPER_BIN)
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Installing $(BUNDLE_NAME) to $(DESTDIR)$(PREF_INSTALL_DIR)"; \
		mkdir -p $(DESTDIR)$(PREF_INSTALL_DIR); \
		cp -R $(BUNDLE_NAME)$(BUNDLE_EXTENSION) $(DESTDIR)$(PREF_INSTALL_DIR)/; \
		echo "Installing network-helper to $(DESTDIR)$(HELPER_INSTALL_DIR)"; \
		mkdir -p $(DESTDIR)$(HELPER_INSTALL_DIR); \
		cp $(HELPER_BIN) $(DESTDIR)$(HELPER_INSTALL_DIR)/; \
	else \
		echo "Installing $(BUNDLE_NAME) to $(PREF_INSTALL_DIR)"; \
		mkdir -p $(PREF_INSTALL_DIR); \
		cp -R $(BUNDLE_NAME)$(BUNDLE_EXTENSION) $(PREF_INSTALL_DIR)/; \
		echo "Installing network-helper to $(HELPER_INSTALL_DIR)"; \
		cp $(HELPER_BIN) $(HELPER_INSTALL_DIR)/; \
	fi

# Override uninstall target to properly support DESTDIR
uninstall:: custom-uninstall

custom-uninstall:
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Uninstalling $(BUNDLE_NAME) from $(DESTDIR)$(PREF_INSTALL_DIR)"; \
		rm -rf $(DESTDIR)$(PREF_INSTALL_DIR)/$(BUNDLE_NAME)$(BUNDLE_EXTENSION); \
		rm -f $(DESTDIR)$(HELPER_INSTALL_DIR)/network-helper; \
	else \
		echo "Uninstalling $(BUNDLE_NAME) from $(PREF_INSTALL_DIR)"; \
		rm -rf $(PREF_INSTALL_DIR)/$(BUNDLE_NAME)$(BUNDLE_EXTENSION); \
		rm -f $(HELPER_INSTALL_DIR)/network-helper; \
	fi

# Override built-in install targets to do nothing
$(BUNDLE_NAME).install.bundle.variables::
	@true

shared-instance-bundle-install::
	@true


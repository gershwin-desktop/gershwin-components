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

BUNDLE_NAME = Sharing

Sharing_OBJC_FILES = \
	SharingPane.m \
	SharingController.m \
	GSServiceDiscoveryManager.m \
	GSXrdpSession.m \
	SharingCloud.m

Sharing_C_FILES = nextbsd.c publishd-core.c

Sharing_RESOURCE_FILES = Sharing.png Dependencies-SSH.plist Dependencies-VNC.plist \
	Dependencies-AFP.plist Dependencies-RDP.plist Dependencies-Cloud.plist
Sharing_LOCALIZED_RESOURCE_FILES = Localizable.strings InfoPlist.strings
Sharing_LANGUAGES = English German Japanese
Sharing_BUNDLE_LIBS = -lPreferencePanes
Sharing_PRINCIPAL_CLASS = SharingPane

# For network operations. dlopen/dlsym are in libc on OpenBSD and NetBSD (no libdl to
# link against), so only add -ldl on other platforms.
SHARING_UNAME_S := $(shell uname -s)
ifneq ($(filter OpenBSD NetBSD,$(SHARING_UNAME_S)),)
Sharing_LDFLAGS =
else
Sharing_LDFLAGS = -ldl
endif

PREF_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Bundles
HELPER_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Tools
BUNDLE_EXTENSION = .prefPane

include $(GNUSTEP_MAKEFILES)/bundle.make

# Build the sharing-helper as a standalone C program (no GNUstep dependency)
# This allows it to run with elevated privileges without needing GNUstep libraries in the path
HELPER_SRC = sharing-helper.c
HELPER_BIN = obj/sharing-helper

$(HELPER_BIN): $(HELPER_SRC) sshd-x11.c sshd-x11.h nextbsd.c nextbsd.h publishd-core.c publishd-core.h service-control.c service-control.h
	@mkdir -p obj
	$(CC) -O2 -Wall -o $@ $(HELPER_SRC) sshd-x11.c nextbsd.c publishd-core.c service-control.c

# publishd announces the running services from boot on, before any login;
# plain C as well, for the same reason.
PUBLISHD_BIN = obj/publishd

$(PUBLISHD_BIN): publishd.c publishd-core.c publishd-core.h nextbsd.c nextbsd.h
	@mkdir -p obj
	$(CC) -O2 -Wall -Wextra -o $@ publishd.c publishd-core.c nextbsd.c

all:: $(HELPER_BIN) $(PUBLISHD_BIN)

clean::
	rm -f $(HELPER_BIN) $(PUBLISHD_BIN)

# Custom install target
.PHONY: custom-install custom-uninstall

install:: custom-install

custom-install: $(BUNDLE_NAME)$(BUNDLE_EXTENSION) $(HELPER_BIN) $(PUBLISHD_BIN)
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Installing $(BUNDLE_NAME) to $(DESTDIR)$(PREF_INSTALL_DIR)"; \
		mkdir -p $(DESTDIR)$(PREF_INSTALL_DIR); \
		cp -R $(BUNDLE_NAME)$(BUNDLE_EXTENSION) $(DESTDIR)$(PREF_INSTALL_DIR)/; \
		echo "Installing sharing-helper to $(DESTDIR)$(HELPER_INSTALL_DIR)"; \
		mkdir -p $(DESTDIR)$(HELPER_INSTALL_DIR); \
		cp $(HELPER_BIN) $(DESTDIR)$(HELPER_INSTALL_DIR)/sharing-helper; \
		chmod 755 $(DESTDIR)$(HELPER_INSTALL_DIR)/sharing-helper; \
		echo "Installing publishd"; \
		sh publishd-install.sh install $(HELPER_INSTALL_DIR) $(DESTDIR); \
		echo "Creating state directory"; \
		mkdir -p $(DESTDIR)/var/lib/gershwin; \
	else \
		echo "Installing $(BUNDLE_NAME) to $(PREF_INSTALL_DIR)"; \
		mkdir -p $(PREF_INSTALL_DIR); \
		cp -R $(BUNDLE_NAME)$(BUNDLE_EXTENSION) $(PREF_INSTALL_DIR)/; \
		echo "Installing sharing-helper to $(HELPER_INSTALL_DIR)"; \
		mkdir -p $(HELPER_INSTALL_DIR); \
		cp $(HELPER_BIN) $(HELPER_INSTALL_DIR)/sharing-helper; \
		chmod 755 $(HELPER_INSTALL_DIR)/sharing-helper; \
		echo "Installing publishd and starting it"; \
		sh publishd-install.sh install $(HELPER_INSTALL_DIR); \
		echo "Creating state directory"; \
		mkdir -p /var/lib/gershwin; \
		chmod 755 /var/lib/gershwin; \
		echo "Turning on SSH and SFTP by default (first install only)"; \
		$(HELPER_INSTALL_DIR)/sharing-helper apply-defaults || \
			echo "SSH and SFTP stay off for now; the next install turns them on"; \
	fi

custom-uninstall:
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Removing $(BUNDLE_NAME) from $(DESTDIR)$(PREF_INSTALL_DIR)"; \
		rm -rf $(DESTDIR)$(PREF_INSTALL_DIR)/$(BUNDLE_NAME)$(BUNDLE_EXTENSION); \
		echo "Removing sharing-helper from $(DESTDIR)$(HELPER_INSTALL_DIR)"; \
		rm -f $(DESTDIR)$(HELPER_INSTALL_DIR)/sharing-helper; \
		sh publishd-install.sh uninstall $(HELPER_INSTALL_DIR) $(DESTDIR); \
	else \
		echo "Removing $(BUNDLE_NAME) from $(PREF_INSTALL_DIR)"; \
		rm -rf $(PREF_INSTALL_DIR)/$(BUNDLE_NAME)$(BUNDLE_EXTENSION); \
		echo "Removing sharing-helper from $(HELPER_INSTALL_DIR)"; \
		rm -f $(HELPER_INSTALL_DIR)/sharing-helper; \
		sh publishd-install.sh uninstall $(HELPER_INSTALL_DIR); \
	fi

uninstall:: custom-uninstall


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

BUNDLE_NAME = Users

Users_OBJC_FILES = \
	UsersPane.m \
	UGPaneController.m \
	UGPaneViewState.m \
	UGDirectory.m \
	UGAccountRules.m \
	UGDirectoryService.m \
	UGAutoLogin.m \
	UGControls.m \
	UGPanels.m

Users_RESOURCE_FILES = Users.png
Users_LOCALIZED_RESOURCE_FILES = Localizable.strings InfoPlist.strings
Users_LANGUAGES = English German
Users_BUNDLE_LIBS = -lPreferencePanes
Users_PRINCIPAL_CLASS = UsersPane

# LWAutoLogin.h: LoginWindow's automatic login rule (UGAutoLogin.m).
ADDITIONAL_INCLUDE_DIRS += -I../LoginWindow
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Wno-unused-parameter -fobjc-arc -fobjc-arc-exceptions

PREF_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Bundles
BUNDLE_EXTENSION = .prefPane

include $(GNUSTEP_MAKEFILES)/bundle.make

# Install to /System/Library/Bundles/Users.prefPane, where System
# Preferences looks for SYSTEM panes, instead of the bundle default.
.PHONY: custom-install custom-uninstall

install:: custom-install

custom-install: $(BUNDLE_NAME)$(BUNDLE_EXTENSION)
	mkdir -p $(DESTDIR)$(PREF_INSTALL_DIR)
	rm -rf $(DESTDIR)$(PREF_INSTALL_DIR)/$(BUNDLE_NAME)$(BUNDLE_EXTENSION)
	cp -R $(BUNDLE_NAME)$(BUNDLE_EXTENSION) $(DESTDIR)$(PREF_INSTALL_DIR)/

uninstall:: custom-uninstall

custom-uninstall:
	rm -rf $(DESTDIR)$(PREF_INSTALL_DIR)/$(BUNDLE_NAME)$(BUNDLE_EXTENSION)

$(BUNDLE_NAME).install.bundle.variables::
	@true

shared-instance-bundle-install::
	@true

internal-bundle-install::
	@true

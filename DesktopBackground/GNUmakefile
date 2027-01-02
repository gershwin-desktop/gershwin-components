# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later

# sudo drops GNUSTEP_MAKEFILES and the PATH to the GNUstep tools.
ifeq ($(GNUSTEP_MAKEFILES),)
 export PATH := $(PATH):/System/Library/Tools
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
export GNUSTEP_MAKEFILES
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

BUNDLE_NAME = DesktopBackground
DesktopBackground_OBJC_FILES = DesktopBackgroundPreferences.m DesktopBackgroundSettings.m
DesktopBackground_RESOURCE_FILES = DesktopBackground.tiff
DesktopBackground_BUNDLE_LIBS = -lPreferencePanes
DesktopBackground_OBJCFLAGS = -Wall -Wextra -Werror -Wno-unused-parameter -Wno-import
DesktopBackground_PRINCIPAL_CLASS = DesktopBackgroundPreferences
PREF_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Bundles
BUNDLE_EXTENSION = .prefPane

# Localized text: English.lproj, German.lproj and Japanese.lproj
DesktopBackground_LANGUAGES = English German Japanese
DesktopBackground_LOCALIZED_RESOURCE_FILES = Localizable.strings InfoPlist.strings

# Shared sources
ADDITIONAL_INCLUDE_DIRS += -I../Keyboard -I../DesktopBackground

include $(GNUSTEP_MAKEFILES)/bundle.make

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

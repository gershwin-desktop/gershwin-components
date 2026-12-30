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

SUBPROJECTS = efivar

# Compiler flags for production builds
Keyboard_OBJCFLAGS += -Wall -Wextra -Werror -O2

BUNDLE_NAME = Keyboard
Keyboard_OBJC_FILES = KeyboardPane.m KeyboardController.m KeyboardSettings.m \
	ModifierKeysController.m ModifierKeySettings.m
# The Shortcuts tab
Keyboard_OBJC_FILES += ../GlobalShortcuts/GlobalShortcutsController.m \
	../GlobalShortcuts/GSKeyComboFormatting.m ../GlobalShortcuts/GSShortcutActions.m
ADDITIONAL_INCLUDE_DIRS += -I../GlobalShortcuts
Keyboard_RESOURCE_FILES = Keyboard.png
# Loading a layout into the X server lives in libKeyboardBackend
# (Libraries/KeyboardBackend, sources in this directory), shared with
# gershwin-apply-settings, which loads the saved layout again at login.  The
# tabs are libPaneTabs (Libraries/PaneTabs).  The build-tree directories come
# first so an uninstalled build uses the libraries it was built with.
Keyboard_BUNDLE_LIBS = -lPaneTabs -lPreferencePanes -lKeyboardBackend
ADDITIONAL_INCLUDE_DIRS += -I../Libraries
ADDITIONAL_LIB_DIRS += -L../Libraries/PaneTabs/obj -L../Libraries/KeyboardBackend/obj
Keyboard_PRINCIPAL_CLASS = KeyboardPane
PREF_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Bundles
BUNDLE_EXTENSION = .prefPane

# Localized text: English.lproj, German.lproj and Japanese.lproj
Keyboard_LANGUAGES = English German Japanese
Keyboard_LOCALIZED_RESOURCE_FILES = Localizable.strings InfoPlist.strings

include $(GNUSTEP_MAKEFILES)/bundle.make

# Custom install target that completely overrides built-in behavior
.PHONY: custom-install custom-uninstall

install:: custom-install

# Shortcuts was a pane of its own before it became a tab of this one; an update
# must not leave the old one beside it.
custom-install: $(BUNDLE_NAME)$(BUNDLE_EXTENSION)
	@rm -rf $(DESTDIR)$(PREF_INSTALL_DIR)/GlobalShortcuts$(BUNDLE_EXTENSION)
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Installing $(BUNDLE_NAME) to $(DESTDIR)$(PREF_INSTALL_DIR)"; \
		mkdir -p $(DESTDIR)$(PREF_INSTALL_DIR); \
		cp -R $(BUNDLE_NAME)$(BUNDLE_EXTENSION) $(DESTDIR)$(PREF_INSTALL_DIR)/; \
	else \
		echo "Installing $(BUNDLE_NAME) to $(PREF_INSTALL_DIR)"; \
		mkdir -p $(PREF_INSTALL_DIR); \
		cp -R $(BUNDLE_NAME)$(BUNDLE_EXTENSION) $(PREF_INSTALL_DIR)/; \
	fi

# Override uninstall target to properly support DESTDIR
uninstall:: custom-uninstall

custom-uninstall:
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Uninstalling $(BUNDLE_NAME) from $(DESTDIR)$(PREF_INSTALL_DIR)"; \
		rm -rf $(DESTDIR)$(PREF_INSTALL_DIR)/$(BUNDLE_NAME)$(BUNDLE_EXTENSION); \
	else \
		echo "Uninstalling $(BUNDLE_NAME) from $(PREF_INSTALL_DIR)"; \
		rm -rf $(PREF_INSTALL_DIR)/$(BUNDLE_NAME)$(BUNDLE_EXTENSION); \
	fi

# Override built-in install targets to do nothing
$(BUNDLE_NAME).install.bundle.variables::
	@true

shared-instance-bundle-install::
	@true

internal-bundle-install::
	@true

.PHONY: install uninstall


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

# lcms2 is needed for ICC color profile support.  If absent we skip the build.
HAVE_LCMS2 := $(shell pkg-config --exists lcms2 2>/dev/null && echo yes || echo no)

ifeq ($(HAVE_LCMS2),yes)

BUNDLE_NAME = Color
Color_OBJC_FILES = ColorPrefPane.m DisplayManager.m ProfileParser.m
Color_RESOURCE_FILES = Color.png
# ProfileApplier lives in libColorProfileBackend (Libraries/ColorProfileBackend,
# sources in this directory), shared with gershwin-apply-settings, which loads
# the recorded profiles again at login.  The build-tree directory comes first
# so an uninstalled build links the library it was built with.
Color_BUNDLE_LIBS = -lPreferencePanes -lColorProfileBackend -lXrandr -lX11 -llcms2
ADDITIONAL_LIB_DIRS += -L../Libraries/ColorProfileBackend/obj
Color_PRINCIPAL_CLASS = ColorPrefPane
PREF_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Bundles
BUNDLE_EXTENSION = .prefPane

# Localized text: English.lproj and Japanese.lproj
Color_LANGUAGES = English Japanese
Color_LOCALIZED_RESOURCE_FILES = Localizable.strings InfoPlist.strings

include $(GNUSTEP_MAKEFILES)/bundle.make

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

else

all::
	@echo "Color: lcms2 not found, skipping"

build::
	@echo "Color: lcms2 not found, skipping"

install::
	@echo "Color: lcms2 not found, skipping install"

clean::
	@echo "Color: lcms2 not found, nothing to clean"

distclean::
	@echo "Color: lcms2 not found, nothing to clean"

endif

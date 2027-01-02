# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

APP_NAME = SystemPreferences
SystemPreferences_OBJC_FILES = main.m SPController.m SPGridView.m SPPane.m \
	SPCatalog.m SPSlide.m SPWindow.m SPBarView.m SPExtent.m
SystemPreferences_RESOURCE_FILES = SystemPreferences.tiff
SystemPreferences_APPLICATION_ICON = SystemPreferences.tiff
SystemPreferences_LANGUAGES = English German Japanese
SystemPreferences_LOCALIZED_RESOURCE_FILES = Localizable.strings
SystemPreferences_GUI_LIBS += -lPreferencePanes

# The build tree comes first so an uninstalled framework is used.
ADDITIONAL_INCLUDE_DIRS += -I../../Keyboard -Iderived
ADDITIONAL_LIB_DIRS += -L../PreferencePanes/PreferencePanes.framework/Versions/Current
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Werror -Wno-unused-parameter -Wno-import

include $(GNUSTEP_MAKEFILES)/application.make

# The command line name that other programs start.
after-install::
	$(MKDIRS) $(DESTDIR)$(GNUSTEP_SYSTEM_TOOLS)
	rm -f $(DESTDIR)$(GNUSTEP_SYSTEM_TOOLS)/SystemPreferences
	$(LN_S) ../../Applications/SystemPreferences.app/SystemPreferences \
	  $(DESTDIR)$(GNUSTEP_SYSTEM_TOOLS)/SystemPreferences
before-all::
	$(MKDIRS) derived/PreferencePanes
	cp ../PreferencePanes/*.h derived/PreferencePanes/

# Its settings are in the Keyboard pane now; a copy left from an earlier
# install would show them twice.
after-install::
	rm -rf $(DESTDIR)$(GNUSTEP_SYSTEM_LIBRARY)/Bundles/ModifierKeys.prefPane

after-clean::
	rm -rf derived

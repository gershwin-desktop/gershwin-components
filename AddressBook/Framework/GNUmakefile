#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# AddressBook.framework: the address book every program of the desktop
# shares (cards and groups as vCard files in ~/Library/Address Book), and
# the views that show it.
#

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

FRAMEWORK_NAME = AddressBook
VERSION = 1.0

AddressBook_OBJC_FILES = \
	ABGlobals.m \
	ABMultiValue.m \
	ABRecord.m \
	ABPerson.m \
	ABGroup.m \
	ABSearchElement.m \
	ABVCard.m \
	ABAddressBook.m \
	ABPersonView.m \
	ABPeoplePickerView.m

AddressBook_LANGUAGES = English Japanese
AddressBook_LOCALIZED_RESOURCE_FILES = Localizable.strings

AddressBook_HEADER_FILES = \
	AddressBook.h \
	ABTypedefs.h \
	ABGlobals.h \
	ABMultiValue.h \
	ABRecord.h \
	ABPerson.h \
	ABGroup.h \
	ABSearchElement.h \
	ABAddressBook.h \
	ABImageLoading.h \
	ABActions.h \
	ABExtensions.h \
	AddressBookUI.h \
	ABPersonView.h \
	ABPeoplePickerView.h

AddressBook_HEADER_FILES_INSTALL_DIR = AddressBook

ADDITIONAL_OBJCFLAGS += -fobjc-arc -fobjc-arc-exceptions -Wall -Wextra -Wno-unused-parameter
ADDITIONAL_INCLUDE_DIRS += -I. -Iderived_src

AddressBook_LIBRARIES_DEPEND_UPON += $(GUI_LIBS) $(FND_LIBS) $(OBJC_LIBS)
ADDITIONAL_LDFLAGS += -ldispatch

FRAMEWORK_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Frameworks

include $(GNUSTEP_MAKEFILES)/framework.make

# A framework holds symlinks (Versions/Current, Headers); BSD cp refuses to
# copy over an installed one, so the old one goes first.
.PHONY: custom-install custom-uninstall
install:: custom-install
custom-install: $(FRAMEWORK_NAME).framework
	mkdir -p $(DESTDIR)$(FRAMEWORK_INSTALL_DIR)
	rm -rf $(DESTDIR)$(FRAMEWORK_INSTALL_DIR)/$(FRAMEWORK_NAME).framework
	cp -R $(FRAMEWORK_NAME).framework $(DESTDIR)$(FRAMEWORK_INSTALL_DIR)/
uninstall:: custom-uninstall
custom-uninstall:
	rm -rf $(DESTDIR)$(FRAMEWORK_INSTALL_DIR)/$(FRAMEWORK_NAME).framework

#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Address Book, the application of the address book: groups, names and
# the card, side by side. Links AddressBook.framework built in ../Framework.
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

APP_NAME = AddressBook
AddressBook_APPLICATION_ICON = AddressBook.png

AddressBook_OBJC_FILES = \
	Sources/main.m \
	Sources/ABAppController.m

AddressBook_RESOURCE_FILES = \
	Resources/AddressBook.png

FRAMEWORK_DIR = $(CURDIR)/../Framework
ADDITIONAL_INCLUDE_DIRS += -I$(FRAMEWORK_DIR)/derived_src -ISources
ADDITIONAL_OBJCFLAGS += -fobjc-arc -Wall -Wextra -Wno-unused-parameter
# The framework of this tree, found by path at build time; at run time the
# installed one in the system's Frameworks.
ADDITIONAL_GUI_LIBS += -L$(FRAMEWORK_DIR)/AddressBook.framework -lAddressBook

AddressBook_LANGUAGES = English Japanese
AddressBook_LOCALIZED_RESOURCE_FILES = Localizable.strings InfoPlist.strings

include $(GNUSTEP_MAKEFILES)/application.make

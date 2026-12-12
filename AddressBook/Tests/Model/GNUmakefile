#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The address book without a window: gmake, then run each ./obj/t_*.
# Each test keeps its cards in a folder of its own (ADDRESSBOOK_DIR), never
# in the user's address book. Links the framework built in this tree.

include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_ABModel t_ABVCard t_ABStore

FRAMEWORK_DIR = $(CURDIR)/../../Framework
ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I$(FRAMEWORK_DIR)/derived_src
ADDITIONAL_OBJCFLAGS += -Wall -Wno-unused-parameter
ADDITIONAL_TOOL_LIBS += -L$(FRAMEWORK_DIR)/AddressBook.framework -lAddressBook
ADDITIONAL_LDFLAGS += -Wl,-rpath,$(FRAMEWORK_DIR)/AddressBook.framework/Versions/Current

t_ABModel_OBJC_FILES = t_ABModel.m
t_ABVCard_OBJC_FILES = t_ABVCard.m
t_ABStore_OBJC_FILES = t_ABStore.m

include $(GNUSTEP_MAKEFILES)/test-tool.make

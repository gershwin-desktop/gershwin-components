#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The system libraries Mail links and where each system keeps them, for the
# application and its tests.

# where this file is, for the address book of this tree
MAIL_TOP := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))

# libxml2 keeps its headers in a directory of their own
MAIL_XML_CFLAGS := $(shell pkg-config --cflags libxml-2.0 2>/dev/null)
ifeq ($(MAIL_XML_CFLAGS),)
MAIL_XML_CFLAGS := -I/usr/include/libxml2 -I/usr/local/include/libxml2
endif
ADDITIONAL_INCLUDE_DIRS += $(MAIL_XML_CFLAGS)

# The adopted sources manage memory by hand (retain/release), so no ARC here.
ADDITIONAL_OBJCFLAGS += -fobjc-runtime=gnustep-2.0 -fblocks -Wno-protocol
ADDITIONAL_CFLAGS += -fblocks

MAIL_UNAME_S := $(shell uname -s)
ifneq ($(filter FreeBSD NextBSD OpenBSD,$(MAIL_UNAME_S)),)
ADDITIONAL_INCLUDE_DIRS += -I/usr/local/include
ADDITIONAL_LIB_DIRS += -L/usr/local/lib
endif

# OAuth clients a distribution registered for its users (README: Gmail and Outlook):
#   gmake MAIL_GOOGLE_CLIENT_ID=... MAIL_GOOGLE_CLIENT_SECRET=... MAIL_MICROSOFT_CLIENT_ID=...
ifneq ($(MAIL_GOOGLE_CLIENT_ID),)
ADDITIONAL_OBJCFLAGS += -DMAIL_GOOGLE_CLIENT_ID='"$(MAIL_GOOGLE_CLIENT_ID)"'
endif
ifneq ($(MAIL_GOOGLE_CLIENT_SECRET),)
ADDITIONAL_OBJCFLAGS += -DMAIL_GOOGLE_CLIENT_SECRET='"$(MAIL_GOOGLE_CLIENT_SECRET)"'
endif
ifneq ($(MAIL_MICROSOFT_CLIENT_ID),)
ADDITIONAL_OBJCFLAGS += -DMAIL_MICROSOFT_CLIENT_ID='"$(MAIL_MICROSOFT_CLIENT_ID)"'
endif

MAIL_SYSTEM_LIBS = -lsqlite3 -lxml2 -lssl -lcrypto -lz -ldispatch -lpthread
# iconv is part of the C library on Linux and FreeBSD, and in a package on
# OpenBSD. Where that package (GNU libiconv) is installed in /usr/local, its
# header comes first on the BSDs and renames the calls to libiconv_*, which
# only its library has.
# res_query: libresolv on Linux (glibc before 2.34 has it only there), the C
# library on the BSDs.
ifeq ($(MAIL_UNAME_S),Linux)
MAIL_SYSTEM_LIBS += -lresolv
endif
ifeq ($(MAIL_UNAME_S),OpenBSD)
MAIL_SYSTEM_LIBS += -liconv
else ifneq ($(filter FreeBSD NextBSD,$(MAIL_UNAME_S)),)
ifneq ($(wildcard /usr/local/include/iconv.h),)
MAIL_SYSTEM_LIBS += -liconv
endif
endif


# The desktop's address book (AddressBook.framework): the one built in this
# tree when there is one (the top-level makefile builds it before Mail), else
# the installed one. The tests also find the built one when they run.
MAIL_AB_DIR := $(abspath $(MAIL_TOP)/../AddressBook/Framework)
ifneq ($(wildcard $(MAIL_AB_DIR)/derived_src/AddressBook),)
ADDITIONAL_INCLUDE_DIRS += -I$(MAIL_AB_DIR)/derived_src
MAIL_AB_LIBS = -L$(MAIL_AB_DIR)/AddressBook.framework -lAddressBook
MAIL_AB_TEST_LIBS = $(MAIL_AB_LIBS) -Wl,-rpath,$(MAIL_AB_DIR)/AddressBook.framework/Versions/Current
else
MAIL_AB_LIBS = -lAddressBook
MAIL_AB_TEST_LIBS = $(MAIL_AB_LIBS)
endif

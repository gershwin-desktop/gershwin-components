#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The system libraries Mail links and where each system keeps them, for the
# application and its tests.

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

MAIL_SYSTEM_LIBS = -lsqlite3 -lxml2 -lssl -lcrypto -lz -ldispatch -lpthread
# iconv is part of the C library on Linux and FreeBSD, and in a package on
# OpenBSD. Where that package (GNU libiconv) is installed in /usr/local, its
# header comes first on the BSDs and renames the calls to libiconv_*, which
# only its library has.
ifeq ($(MAIL_UNAME_S),OpenBSD)
MAIL_SYSTEM_LIBS += -liconv
else ifneq ($(filter FreeBSD NextBSD,$(MAIL_UNAME_S)),)
ifneq ($(wildcard /usr/local/include/iconv.h),)
MAIL_SYSTEM_LIBS += -liconv
endif
endif


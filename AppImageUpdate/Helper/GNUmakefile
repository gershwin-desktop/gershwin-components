#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# zsync2-update, the helper with the zsync2 library linked into it; the
# application's GNUmakefile builds it and copies it into the bundle.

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

CTOOL_NAME = zsync2-update

ZSYNC2 = ../ThirdParty/zsync2
ZSYNC2_C_FILES = rsum.c hash.c state.c range.c md4.c parallel.c zsync.c zmap.c au_sha1.c \
	inflate.c adler32.c inftrees.c zutil.c crc32.c deflate.c compress.c \
	trees.c gzio.c legacy_http.c
ZSYNC2_CC_FILES = zsclient.cpp zsutil.cpp

zsync2-update_C_FILES = $(ZSYNC2_C_FILES)
zsync2-update_CC_FILES = main.cpp install.cpp $(ZSYNC2_CC_FILES)

# Objects of files outside this folder would be written outside obj/.
vpath %.c $(ZSYNC2)/lib/librcksum $(ZSYNC2)/lib/libzsync $(ZSYNC2)/lib/zlib $(ZSYNC2)/src
vpath %.cpp $(ZSYNC2)/src
# SHA-1 of the finished file comes from OpenSSL instead of the portable C of
# the library, which is several times slower.
vpath au_sha1.c compat

# The pkg-config names differ between systems only in where they are found.
DEPENDENCY_CFLAGS := $(shell pkg-config --cflags libcurl libcrypto 2>/dev/null)
DEPENDENCY_LIBS := $(shell pkg-config --libs libcurl libcrypto 2>/dev/null)
ifeq ($(DEPENDENCY_LIBS),)
 $(error libcurl and OpenSSL or LibreSSL with their development files are needed (libcurl4-openssl-dev libssl-dev on Debian))
endif

ADDITIONAL_INCLUDE_DIRS += -I. -Icompat -I$(ZSYNC2)/lib -I$(ZSYNC2)/include -I$(ZSYNC2)/src \
	-I$(ZSYNC2)/lib/librcksum -I$(ZSYNC2)/lib/libzsync
COMMON_FLAGS = -DHAVE_CONFIG_H -D_FILE_OFFSET_BITS=64 -DLARGEFILE_SOURCE \
	-DAPPIMAGEUPDATE_LINUX $(DEPENDENCY_CFLAGS)
ADDITIONAL_CFLAGS += $(COMMON_FLAGS) -D_GNU_SOURCE
ADDITIONAL_CCFLAGS += $(COMMON_FLAGS) -std=c++17 -include compat/zs_compat.h
# The bundled zlib has no gzwrite, which zsclient.cpp names (upstream too
# builds that file against the system zlib).
zsync2-update_TOOL_LIBS += $(DEPENDENCY_LIBS) -lz -lstdc++ -lpthread

# The vendored sources stay as upstream wrote them.
# The rules see the path vpath found, so the flags go by that.
ZSYNC2_DIRS = $(ZSYNC2)/lib/librcksum $(ZSYNC2)/lib/libzsync $(ZSYNC2)/lib/zlib $(ZSYNC2)/src
ZSYNC2_PATHS := $(foreach f,$(ZSYNC2_C_FILES) $(ZSYNC2_CC_FILES),$(firstword $(wildcard $(addsuffix /$(f),$(ZSYNC2_DIRS)))))
$(foreach f,$(ZSYNC2_PATHS),$(eval $(f)_FILE_FLAGS += -w))
main.cpp_FILE_FLAGS += -Wall -Wextra
install.cpp_FILE_FLAGS += -Wall -Wextra

include $(GNUSTEP_MAKEFILES)/ctool.make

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

# NSS module naming conventions:
# - FreeBSD: nss_<name>.so.1
# - NetBSD: nss_<name>.so.0
# - Linux glibc: libnss_<name>.so.2

CC ?= cc
CFLAGS += -Wall -Wextra -fPIC
LDFLAGS += -shared -pthread

# The module reads the DirectoryServices plists itself (no daemon); the
# plist reader and the database are plain C so they load into any process.
NSS_SRCS = nss_gershwin.c dsdb.c plist.c
NSS_HDRS = dsdb.h plist.h

ifeq ($(findstring linux,$(GNUSTEP_HOST_OS)),linux)
NSS_LIB = libnss_gershwin.so.2
else ifeq ($(findstring netbsd,$(GNUSTEP_HOST_OS)),netbsd)
NSS_LIB = nss_gershwin.so.0
else
NSS_LIB = nss_gershwin.so.1
endif
INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARIES)

all: $(NSS_LIB)

$(NSS_LIB): $(NSS_SRCS) $(NSS_HDRS)
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $(NSS_SRCS)

# Host-side unit tests for the plist reader and the database.
check:
	$(MAKE) -C tests check

clean:
	rm -f $(NSS_LIB) *.o
	$(MAKE) -C tests clean

install: $(NSS_LIB)
	install -d $(INSTALL_DIR)
	install -m 755 $(NSS_LIB) $(INSTALL_DIR)/$(NSS_LIB)
ifeq ($(findstring linux,$(GNUSTEP_HOST_OS)),linux)
	install -d /etc/ld.so.conf.d
	@echo "$(INSTALL_DIR)" > /etc/ld.so.conf.d/gershwin.conf
	ldconfig
endif
ifeq ($(findstring netbsd,$(GNUSTEP_HOST_OS)),netbsd)
	# nsdispatch(3) hands the bare file name to dlopen(3), which only
	# searches /usr/lib unless /etc/ld.so.conf says more.
	ln -sf $(INSTALL_DIR)/$(NSS_LIB) /usr/lib/$(NSS_LIB)
endif
ifeq ($(findstring freebsd,$(GNUSTEP_HOST_OS)),freebsd)
	install -d /usr/local/libdata/ldconfig
	@echo "$(INSTALL_DIR)" > /usr/local/libdata/ldconfig/gershwin
	ldconfig
endif


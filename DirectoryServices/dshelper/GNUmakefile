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

TOOL_NAME = dshelper

# DSUserStore reads the users database the way dscli writes it.
dshelper_OBJC_FILES = \
	main.m \
	dshelper.m \
	../dscli/DSUserStore.m

ADDITIONAL_INCLUDE_DIRS += -I../dscli

dshelper_HEADER_FILES = \
	dshelper.h

dshelper_OBJCFLAGS = -fobjc-arc
dshelper_LDFLAGS = -ldispatch -lBlocksRuntime
# crypt(3) is in a separate libcrypt on Linux and FreeBSD, but is part of libc
# on OpenBSD (there is no libcrypt to link against).
ifneq ($(findstring openbsd,$(GNUSTEP_HOST_OS)),openbsd)
dshelper_LDFLAGS += -lcrypt
endif

# Install to /System/Library/Tools
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

include $(GNUSTEP_MAKEFILES)/tool.make

# Install service files (platform-specific)
after-install::
ifeq ($(findstring freebsd,$(GNUSTEP_HOST_OS)),freebsd)
	@# NextBSD builds as freebsd but runs launchd, which never reads rc.d;
	@# its dspromote advertises a server itself, so dshelper needs no job.
	@if [ -e /bin/nextbsd-version ]; then \
		echo "NextBSD: no rc.d script installed for dshelper"; \
	else \
		$(MKINSTALLDIRS) /usr/local/etc/rc.d; \
		$(INSTALL) -m 555 dshelper.rc /usr/local/etc/rc.d/dshelper; \
	fi
endif
ifeq ($(findstring linux,$(GNUSTEP_HOST_OS)),linux)
	@if command -v systemctl >/dev/null 2>&1; then \
		$(MKINSTALLDIRS) /etc/systemd/system; \
		$(INSTALL) -m 644 dshelper.service /etc/systemd/system/dshelper.service; \
		$(INSTALL) -m 644 gdomap.service /etc/systemd/system/gdomap.service; \
		echo "Installed systemd services (dshelper + gdomap)"; \
	elif [ -d /etc/init.d ]; then \
		$(INSTALL) -m 755 dshelper.init /etc/init.d/dshelper; \
		echo "Installed sysvinit script"; \
	else \
		echo "No supported init system detected"; \
	fi
endif

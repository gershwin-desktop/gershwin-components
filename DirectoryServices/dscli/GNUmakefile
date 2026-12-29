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

TOOL_NAME = dscli

dscli_OBJC_FILES = \
	main.m \
	DSUserCheck.m \
	DSUserRecords.m \
	DSPlatform.m \
	DSPlatformFreeBSD.m \
	DSPlatformLinux.m

dscli_OBJCFLAGS = -fobjc-arc
dscli_LDFLAGS = -Wl,-rpath,$(GNUSTEP_SYSTEM_LIBRARIES)
# crypt(3) is in a separate libcrypt on Linux and FreeBSD, but is part of libc
# on OpenBSD (there is no libcrypt to link against).
ifneq ($(findstring openbsd,$(GNUSTEP_HOST_OS)),openbsd)
dscli_LDFLAGS += -lcrypt
endif

# Install to /System/Library/Tools
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

include $(GNUSTEP_MAKEFILES)/tool.make

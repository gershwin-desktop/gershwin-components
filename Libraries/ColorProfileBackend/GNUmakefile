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

LIBRARY_NAME = libColorProfileBackend
VERSION = 1.0

# The Display prefPane (Color tab) loads display profiles live and gershwin-apply-settings
# loads the recorded ones again at login (gamma tables do not survive an X
# restart); both go through this one class so they load a profile the same way.
libColorProfileBackend_OBJC_FILES = \
	../../Color/ProfileApplier.m

libColorProfileBackend_HEADER_FILES_DIR = ../../Color
libColorProfileBackend_HEADER_FILES = \
	ProfileApplier.h

libColorProfileBackend_HEADER_FILES_INSTALL_DIR = ColorProfileBackend
libColorProfileBackend_FRAMEWORKS_DEPEND_UPON = Foundation
libColorProfileBackend_LIBRARIES_DEPEND_UPON += -lXrandr -lX11

# lcms2 reads a profile's calibration curves.  Without it the library still
# builds, for gershwin-apply-settings, and loads no profiles; the Display
# pane has no Color tab then either.
ifeq ($(shell pkg-config --exists lcms2 2>/dev/null && echo yes),yes)
libColorProfileBackend_LIBRARIES_DEPEND_UPON += $(shell pkg-config --libs lcms2)
libColorProfileBackend_OBJCFLAGS += $(shell pkg-config --cflags lcms2)
else
libColorProfileBackend_OBJCFLAGS += -DCPB_WITHOUT_LCMS2
endif

libColorProfileBackend_OBJCFLAGS += -Wall -Wextra -Werror

include $(GNUSTEP_MAKEFILES)/library.make

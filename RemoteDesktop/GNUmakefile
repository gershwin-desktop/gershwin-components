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

GNUSTEP_SYSTEM_APPS := $(GNUSTEP_SYSTEM_APPS)/Utilities
GNUSTEP_LOCAL_APPS := $(GNUSTEP_LOCAL_APPS)/Utilities

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

# libvncclient (from libvncserver) is required. Not every requirement list in
# gershwin-developer/Library/OSSupport provisions it, so probe for its header
# and skip this component with a clear message instead of failing the tree.
VNC_PROBE_CC := $(CC)
ifeq ($(strip $(VNC_PROBE_CC)),)
VNC_PROBE_CC := $(shell command -v clang 2>/dev/null || command -v cc 2>/dev/null || command -v gcc 2>/dev/null)
endif
ifneq ($(strip $(VNC_PROBE_CC)),)
VNCCLIENT_AVAILABLE := $(shell printf '#include <rfb/rfbclient.h>\n' | \
	$(VNC_PROBE_CC) -I/usr/local/include $(shell pkg-config --cflags libvncclient 2>/dev/null) -x c -E - >/dev/null 2>&1 && echo yes)
endif

ifneq ($(VNCCLIENT_AVAILABLE),yes)

.PHONY: all build install clean distclean check

all build install clean distclean check:
	@echo "RemoteDesktop: SKIPPED -- rfb/rfbclient.h not found (libvncserver)."
	@echo "RemoteDesktop: install the libvncserver development package, then"
	@echo "RemoteDesktop:   re-run to build this component."

else

APP_NAME = RemoteDesktop
PACKAGE_NAME = RemoteDesktop
VERSION = 0.1

RemoteDesktop_PRINCIPAL_CLASS = NSApplication
RemoteDesktop_APPLICATION_ICON = RemoteDesktop.icns

RemoteDesktop_HEADER_FILES = \
	RemoteDesktop.h \
	VNCClient.h \
	VNCWindow.h \
	VNCKeys.h \
	RDPKeys.h \
	RDPClient.h \
	RDPWindow.h

RemoteDesktop_OBJC_FILES = \
	Main.m \
	RemoteDesktop.m \
	VNCClient.m \
	VNCWindow.m \
	VNCKeys.m \
	RDPKeys.m \
	RDPClient.m \
	RDPWindow.m

RemoteDesktop_RESOURCE_FILES = \
	RemoteDesktop.icns

RemoteDesktop_LOCALIZED_RESOURCE_FILES =

# VNCClient.m includes <rfb/rfbclient.h> and calls libvncclient directly, so
# VNC support is not optional: the app cannot be built without it.
RemoteDesktop_CPPFLAGS += $(shell pkg-config --cflags libvncclient 2>/dev/null)
VNCCLIENT_LIBS := $(shell pkg-config --libs libvncclient 2>/dev/null)
ifeq ($(strip $(VNCCLIENT_LIBS)),)
  VNCCLIENT_LIBS := -lvncclient
endif
RemoteDesktop_LDFLAGS += $(VNCCLIENT_LIBS)

# Check for FreeRDP
HAVE_FREERDP := $(shell pkg-config --exists freerdp2 2>/dev/null && echo yes || echo no)

ifeq ($(HAVE_FREERDP),no)
  HAVE_FREERDP := $(shell pkg-config --exists freerdp3 2>/dev/null && echo yes || echo no)
  ifeq ($(HAVE_FREERDP),yes)
    FREERDP_PKG = freerdp3
  endif
else
  FREERDP_PKG = freerdp2
endif

ifeq ($(HAVE_FREERDP),no)
  # Try to find the library directly
  HAVE_FREERDP := $(shell test -f /usr/lib/libfreerdp2.so -o -f /usr/local/lib/libfreerdp2.so && echo yes || echo no)
endif

ifeq ($(HAVE_FREERDP),yes)
  RemoteDesktop_CPPFLAGS += -DHAVE_FREERDP=1
  ifdef FREERDP_PKG
    RemoteDesktop_CPPFLAGS += $(shell pkg-config --cflags $(FREERDP_PKG) winpr2 2>/dev/null || pkg-config --cflags $(FREERDP_PKG) winpr3 2>/dev/null)
    RemoteDesktop_LDFLAGS += $(shell pkg-config --libs $(FREERDP_PKG) winpr2 2>/dev/null || pkg-config --libs $(FREERDP_PKG) winpr3 2>/dev/null)
  else
    RemoteDesktop_LDFLAGS += -lfreerdp2 -lwinpr2
  endif
else
  $(warning FreeRDP not found - RDP support will be disabled at runtime)
endif

# Common compiler flags
RemoteDesktop_CPPFLAGS += -Wall

# Link against GNUstep libraries
RemoteDesktop_GUI_LIBS += -lgnustep-gui -lgnustep-base

include $(GNUSTEP_MAKEFILES)/application.make

before-install::
	mkdir -p $(GNUSTEP_APPS)

endif

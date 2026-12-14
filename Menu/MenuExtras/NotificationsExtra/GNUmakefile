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

BUNDLE_NAME = Notifications
BUNDLE_EXTENSION = .gsmenuextra
Notifications_INSTALL_DIR = /System/Library/MenuExtras

Notifications_PRINCIPAL_CLASS = NotificationsExtra
Notifications_OBJC_FILES = \
	NotificationsExtra.m \
	NotificationCenter.m \
	NotificationText.m \
	NotificationBus.m \
	NotificationPresenter.m \
	NotificationIcon.m \
	NotificationActivator.m \
	NotificationStackLayout.m \
	NotificationShape.m

# The bus is served by this extra itself, over a connection of its own, so
# the bundle links libdbus rather than borrowing Menu's connection.  Built
# with ARC like the rest of the desktop.
DBUS_CFLAGS := $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
DBUS_LIBS := $(shell pkg-config --libs dbus-1 2>/dev/null || echo "-ldbus-1")
ADDITIONAL_OBJCFLAGS += -I../.. $(DBUS_CFLAGS) -fobjc-arc -fobjc-arc-exceptions
Notifications_BUNDLE_LIBS += $(DBUS_LIBS) -lX11

include $(GNUSTEP_MAKEFILES)/bundle.make

# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The notifications status item: the server of org.freedesktop.Notifications
# and its bubbles are the Notification classes beside it; the bundle serves the bus over a connection of its own, so it links
# libdbus rather than borrowing Menu's.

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
BUNDLE_EXTENSION = .bundle
Notifications_PRINCIPAL_CLASS = NotificationsStatusItem
Notifications_OBJC_FILES = NotificationsStatusItem.m \
	NotificationCenter.m \
	NotificationText.m \
	NotificationBus.m \
	NotificationPresenter.m \
	NotificationIcon.m \
	NotificationActivator.m \
	NotificationStackLayout.m \
	NotificationShape.m

DBUS_CFLAGS := $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
DBUS_LIBS := $(shell pkg-config --libs dbus-1 2>/dev/null || echo "-ldbus-1")
ADDITIONAL_CPPFLAGS += $(DBUS_CFLAGS)
Notifications_BUNDLE_LIBS += $(DBUS_LIBS) -lX11
# The toolkit's display server header, which NotificationShape.m includes,
# declares methods without a return type.
NotificationShape.m_FILE_FLAGS += -Wno-missing-method-return-type

SHARED_CODE = yes
STRINGS = yes

include ../Shared/Shared.make
include $(GNUSTEP_MAKEFILES)/bundle.make

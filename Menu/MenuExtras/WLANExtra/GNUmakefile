include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

BUNDLE_NAME = WLAN
BUNDLE_EXTENSION = .gsmenuextra

WLAN_PRINCIPAL_CLASS = WLANExtra
WLAN_OBJC_FILES = WLANExtra.m WLANMenuListPolicy.m
# Kept once, next to the pane that offers the same network.
WLAN_RESOURCE_FILES = ../../../Network/Dependencies-AccessPoint.plist

WLAN_BUNDLE_LIBS += -lNetworkBackend
ADDITIONAL_OBJCFLAGS += -I../.. -I../../../Network -I/System/Library/Headers/NetworkBackend -fobjc-arc

include $(GNUSTEP_MAKEFILES)/bundle.make


# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The WLAN status item.  It links the network backends of
# libNetworkBackend, as the old WLAN extra and the Network pane do; the
# list policy and the password helper wlanauth are the old extra's,
# compiled unchanged from there (wlanauth with its own makefile, without
# ARC as it was written), and the helper is carried at the top of the
# bundle, where the toolkit takes the bundle for its main bundle: the
# helper then reads the bundle's strings, as it read Menu.app's.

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

OLD_EXTRA = ../../../../Menu/MenuExtras/WLANExtra
BUNDLE_NAME = WLAN
BUNDLE_EXTENSION = .bundle
WLAN_PRINCIPAL_CLASS = WLANStatusItem
WLAN_OBJC_FILES = WLANStatusItem.m $(OLD_EXTRA)/WLANMenuListPolicy.m
# Kept once, next to the pane that offers the same network.
WLAN_RESOURCE_FILES = ../../../../Network/Dependencies-AccessPoint.plist
WLAN_BUNDLE_LIBS += -lNetworkBackend
ADDITIONAL_INCLUDE_DIRS += -I$(OLD_EXTRA) -I../../../../Network -I/System/Library/Headers/NetworkBackend
SHARED_CODE = yes
STRINGS = yes
ICONS = wlan wlan-good wlan-ok wlan-weak wlan-disabled wlan-off \
	wlan-locked wlan-good-locked wlan-ok-locked wlan-weak-locked

include ../Shared/Shared.make
include $(GNUSTEP_MAKEFILES)/bundle.make

after-all::
	@$(MAKE) -s --no-print-directory -C $(OLD_EXTRA)/wlanauth MAKEFLAGS= all
	@cp $(OLD_EXTRA)/wlanauth/obj/wlanauth WLAN.bundle/wlanauth

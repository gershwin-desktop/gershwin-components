# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The Bluetooth status item: the radio and the connected devices.  The
# stack is read through libBluetoothBackend, shared with the Bluetooth
# pane; what a reading shows and how readings are taken off the main
# thread are the old Bluetooth extra's BluetoothMenuState and
# BluetoothMenuRefresher, compiled from there unchanged.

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

BUNDLE_NAME = Bluetooth
BUNDLE_EXTENSION = .bundle
Bluetooth_PRINCIPAL_CLASS = BluetoothStatusItem
EXTRA = ../../../../Menu/MenuExtras/BluetoothExtra
vpath %.m $(EXTRA)
Bluetooth_OBJC_FILES = BluetoothStatusItem.m BluetoothMenuState.m BluetoothMenuRefresher.m
ICONS = bluetooth bluetooth-connected bluetooth-disabled bluetooth-off

ADDITIONAL_INCLUDE_DIRS += -I$(EXTRA) -I../../../../Bluetooth -I/System/Library/Headers/BluetoothBackend
Bluetooth_BUNDLE_LIBS += -lBluetoothBackend -ldispatch

SHARED_CODE = yes
STRINGS = yes

include ../Shared/Shared.make
include $(GNUSTEP_MAKEFILES)/bundle.make

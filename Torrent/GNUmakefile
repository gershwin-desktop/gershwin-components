# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only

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

APP_NAME = Torrent
Torrent_OBJC_FILES = \
	main.m \
	TorrentAddController.m \
	TorrentAppDelegate.m \
	TorrentBencode.m \
	TorrentCell.m \
	TorrentDetails.m \
	TorrentFileNode.m \
	TorrentFileTreeView.m \
	TorrentFilter.m \
	TorrentFilterBar.m \
	TorrentFormat.m \
	TorrentHttpTransport.m \
	TorrentIcons.m \
	TorrentInfoText.m \
	TorrentItem.m \
	TorrentMainMenu.m \
	TorrentMetainfo.m \
	TorrentNewController.m \
	TorrentPreferencesController.m \
	TorrentPrompts.m \
	TorrentPropertiesController.m \
	TorrentRpcSession.m \
	TorrentSession.m \
	TorrentStatsController.m \
	TorrentStatusBar.m \
	TorrentText.m \
	TorrentViews.m \
	TorrentWindowController.m

# The engine and the maker include libtransmission's C++ headers, so they are
# Objective-C++, which gnustep-make compiles with the C++ compiler.
Torrent_OBJCC_FILES = TorrentEngine.mm TorrentMaker.mm

# The pinned libtransmission and how to link it, from build-libtransmission.sh.
# Its headers name themselves libtransmission/..., so a shim gives the source
# directory that name.
ifeq ($(wildcard ThirdParty/transmission.make),)
ifneq ($(MAKECMDGOALS),clean)
ifneq ($(MAKECMDGOALS),distclean)
$(error Torrent needs its libtransmission: run ./build-libtransmission.sh first)
endif
endif
endif
-include ThirdParty/transmission.make
TRANSMISSION_SHIM = obj/transmission-include
ADDITIONAL_INCLUDE_DIRS += -I$(TRANSMISSION_SHIM)

# NSStatusBar's behavior, for the notification area icon (Libraries/StatusBar).
ADDITIONAL_GUI_LIBS += -lStatusBar

# Libraries go after the objects: a static archive ahead of them is skipped.
Torrent_OBJC_LIBS += $(TRANSMISSION_LIBS) -lstdc++

ADDITIONAL_OBJCFLAGS = -Wall -Wextra -fobjc-arc
ADDITIONAL_OBJCCFLAGS = -std=c++20 -Wall -Wextra -fobjc-arc

# Transmission's icons; Icons/SOURCES.md has their license.
Torrent_RESOURCE_FILES = $(wildcard Icons/*.png) Icons/SOURCES.md
Torrent_APPLICATION_ICON = Torrent.png

include $(GNUSTEP_MAKEFILES)/application.make

# Below the include, so the build's own default goal stays first.
before-all:: $(TRANSMISSION_SHIM)/libtransmission

$(TRANSMISSION_SHIM)/libtransmission:
	mkdir -p $(TRANSMISSION_SHIM)
	ln -sfn $(TRANSMISSION_HEADERS) $@

# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Headless tests of what Torrent shows and asks for: formatting, status texts,
# filtering and sorting, .torrent reading, the file tree and the RPC session
# against a stand-in transport. Build with "gmake", then run ./obj/t_*.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_TorrentText t_TorrentFilter t_TorrentMetainfo t_TorrentRpcSession t_TorrentMaker t_TorrentCell

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -fobjc-arc -Wall -Wextra -Wno-import -Wno-unused-parameter

t_TorrentText_OBJC_FILES = t_TorrentText.m ../../TorrentText.m ../../TorrentFormat.m ../../TorrentItem.m
t_TorrentFilter_OBJC_FILES = t_TorrentFilter.m ../../TorrentFilter.m ../../TorrentItem.m
t_TorrentMetainfo_OBJC_FILES = t_TorrentMetainfo.m ../../TorrentBencode.m ../../TorrentMetainfo.m \
	../../TorrentFileNode.m ../../TorrentDetails.m
t_TorrentRpcSession_OBJC_FILES = t_TorrentRpcSession.m ../../TorrentRpcSession.m ../../TorrentSession.m \
	../../TorrentItem.m ../../TorrentDetails.m

# The list cell needs AppKit, but no display.
t_TorrentCell_OBJC_FILES = t_TorrentCell.m ../../TorrentCell.m ../../TorrentItem.m ../../TorrentFormat.m \
	../../TorrentText.m ../../TorrentIcons.m
t_TorrentCell_TOOL_LIBS = -lgnustep-gui

# The maker runs on libtransmission itself; see the application's makefile.
-include ../../ThirdParty/transmission.make
t_TorrentMaker_OBJC_FILES = t_TorrentMaker.m ../../TorrentMetainfo.m ../../TorrentBencode.m ../../TorrentDetails.m
t_TorrentMaker_OBJCC_FILES = ../../TorrentMaker.mm
t_TorrentMaker_TOOL_LIBS = $(TRANSMISSION_LIBS) -lstdc++
ADDITIONAL_INCLUDE_DIRS += -Iobj/transmission-include
ADDITIONAL_OBJCCFLAGS += -std=c++20 -fobjc-arc -Wall -Wextra -Wno-unused-parameter

# ObjectTesting's macros retain and release by hand.
t_TorrentText.m_FILE_FLAGS += -fno-objc-arc
t_TorrentFilter.m_FILE_FLAGS += -fno-objc-arc
t_TorrentMetainfo.m_FILE_FLAGS += -fno-objc-arc
t_TorrentRpcSession.m_FILE_FLAGS += -fno-objc-arc
t_TorrentMaker.m_FILE_FLAGS += -fno-objc-arc
t_TorrentCell.m_FILE_FLAGS += -fno-objc-arc -fobjc-weak

include $(GNUSTEP_MAKEFILES)/test-tool.make

before-all:: obj/transmission-include/libtransmission

obj/transmission-include/libtransmission:
	mkdir -p obj/transmission-include
	ln -sfn $(TRANSMISSION_HEADERS) $@

#
# GNUmakefile for Player (Video & Audio Player)
#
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

APP_NAME = Player
PACKAGE_NAME = Player
Player_PRINCIPAL_CLASS = NSApplication
Player_APPLICATION_ICON = Player.png

#
# Resource files
#
Player_RESOURCE_FILES = \
	Resources/Player.png

Player_LOCALIZED_RESOURCE_FILES = \
	Localizable.strings

Player_LANGUAGES = English German Japanese


#
# Source files
#
Player_HEADER_FILES = \
	PlayerController.h \
	PlayerController+Private.h \
	PlayerMediaRemote.h \
	PlayerSession.h \
	PlayerPlaybackMachine.h \
	PlayerViewState.h \
	PlayerPlaylist.h \
	PlayerMenu.h \
	PlayerViews.h \
	PlayerToolbar.h \
	PlayerAsync.h \
	PlayerMediaInfo.h \
	PlayerResumeStore.h \
	PlayerTimeStretch.h \
	RadioStation.h \
	RadioBrowser.h \
	StreamPlayer.h \
	RadioManager.h \
	YTDLPBackend.h \
	PreferencesController.h \
	Podcast.h \
	PodcastEpisode.h \
	PodcastChapter.h \
	PodcastSearch.h \
	PodcastFeedParser.h \
	PodcastManager.h \
	Audiobook.h \
	AudiobookLibrary.h \
	AudiobookPlayback.h \
	PodcastLibrary.h \
	PodcastShowSettings.h \
	PodcastQueue.h \
	PodcastShowNotes.h \
	PodcastOPML.h \
	PodcastListening.h \
	PodcastNotesText.h \
	PodcastHTTP.h \
	PodcastSharedFile.h \
	PodcastPlaybackMemory.h \
	CaptureDevices.h \
	CaptureRecorder.h \
	CaptureSession.h \
	CaptureWindowController.h

Player_OBJC_FILES = \
	PlayerController.m \
	PlayerController+Radio.m \
	PlayerMediaRemote.m \
	../MediaRemote/GSMediaPlayer2.m \
	PlayerSession.m \
	PlayerPlaybackMachine.m \
	PlayerViewState.m \
	PlayerPlaylist.m \
	PlayerMenu.m \
	PlayerViews.m \
	PlayerToolbar.m \
	PlayerAsync.m \
	PlayerMediaInfo.m \
	PlayerResumeStore.m \
	RadioStation.m \
	RadioBrowser.m \
	StreamPlayer.m \
	RadioManager.m \
	YTDLPBackend.m \
	PreferencesController.m \
	Podcast.m \
	PodcastEpisode.m \
	PodcastChapter.m \
	PodcastSearch.m \
	PodcastFeedParser.m \
	PodcastManager.m \
	Audiobook.m \
	AudiobookLibrary.m \
	AudiobookPlayback.m \
	PodcastLibrary.m \
	PodcastShowSettings.m \
	PodcastQueue.m \
	PodcastShowNotes.m \
	PodcastOPML.m \
	PodcastListening.m \
	PodcastNotesText.m \
	PodcastHTTP.m \
	PodcastSharedFile.m \
	PodcastPlaybackMemory.m \
	PlayerController+Podcast.m \
	PlayerController+Audiobook.m \
	CaptureDevices.m \
	CaptureRecorder.m \
	CaptureSession.m \
	CaptureWindowController.m

Player_OBJC_FILES += Player_main.m

#
# ItemFlow framework for album-art carousel
#
# On local builds ItemFlow is usually installed system-wide so -lItemFlow
# is found via default search paths.  On CI, ItemFlow is built in-tree but
# not yet installed — add a -L fallback so the linker finds it either way.
#
ITEMFLOW_SRC := $(CURDIR)/../ItemFlow
ITEMFLOW_LIB := $(ITEMFLOW_SRC)/ItemFlow.framework/Versions/Current
ADDITIONAL_INCLUDE_DIRS += -I$(ITEMFLOW_SRC)
# The media remote protocol shared with Whisper (GSMediaPlayer2)
ADDITIONAL_INCLUDE_DIRS += -I../MediaRemote
ADDITIONAL_LDFLAGS += -L$(ITEMFLOW_LIB)
ADDITIONAL_GUI_LIBS += -lItemFlow -lGL -lGLU
# ItemFlow itself still uses libdispatch; on FreeBSD the strict linker needs it explicitly.
ADDITIONAL_GUI_LIBS += -ldispatch

#
# FFmpeg and libao: playback (StreamPlayer) and tags (PlayerMediaInfo)
#
ADDITIONAL_INCLUDE_DIRS += $(shell pkg-config --cflags libavformat libavcodec libavutil libswresample libswscale)
ADDITIONAL_GUI_LIBS += $(shell pkg-config --libs libavformat libavcodec libavutil libswresample libswscale)
ADDITIONAL_GUI_LIBS += $(shell pkg-config --libs ao)

#
# libavdevice: cameras and microphones (New Movie Recording)
#
ADDITIONAL_INCLUDE_DIRS += $(shell pkg-config --cflags libavdevice)
ADDITIONAL_GUI_LIBS += $(shell pkg-config --libs libavdevice)
ifeq ($(shell uname -s),NextBSD)
ADDITIONAL_OBJCFLAGS += -DCAPTURE_NO_CAMERAS
endif

#
# Xlib, to ask the window manager for full screen (_NET_WM_STATE)
#
ADDITIONAL_INCLUDE_DIRS += $(shell pkg-config --cflags x11)
ADDITIONAL_GUI_LIBS += $(shell pkg-config --libs x11)

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/application.make

-include GNUmakefile.postamble

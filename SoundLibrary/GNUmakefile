#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# GNUmakefile for SoundLibrary, a music library and jukebox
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

APP_NAME = SoundLibrary
PACKAGE_NAME = SoundLibrary
SoundLibrary_PRINCIPAL_CLASS = NSApplication
SoundLibrary_APPLICATION_ICON = SoundLibrary.png
SoundLibrary_RESOURCE_FILES = Resources/SoundLibrary.png

SL_MODEL = \
	Sources/Model/SLTrack.m \
	Sources/Model/SLPlaylist.m \
	Sources/Model/SLSmartRules.m \
	Sources/Model/SLLibrary.m \
	Sources/Model/SLLibraryFormat.m \
	Sources/Model/SLLibraryDatabase.m \
	Sources/Model/SLFileIdentity.m \
	Sources/Model/SLTagMapping.m \
	Sources/Model/SLSongList.m \
	Sources/Model/SLFormat.m \
	Sources/Model/SLViewState.m \
	Sources/Model/SLEqualizer.m \
	Sources/Model/SLLoudness.m \
	Sources/Model/SLPlayRules.m \
	Sources/Model/SLTrash.m \
	Sources/Model/SLOrganizer.m \
	Sources/Model/SLPlaylistFiles.m \
	Sources/Model/SLPodcastDownloads.m \
	Sources/Model/SLPrintout.m \
	Sources/Model/SLCovers.m \
	Sources/Model/SLEpisodeList.m

SL_UI = \
	Sources/Import/SLImporter.m \
	Sources/Import/SLConverter.m \
	Sources/Import/SLLoudnessAnalyzer.m \
	Sources/Import/SLTagWriter.m \
	Sources/UI/SLAlbumGridView.m \
	Sources/UI/SLAppDelegate.m \
	Sources/UI/SLComingUpWindow.m \
	Sources/UI/SLEqualizerWindow.m \
	Sources/UI/SLGlyphs.m \
	Sources/UI/SLImageTextCell.m \
	Sources/UI/SLInfoPanel.m \
	Sources/UI/SLLayout.m \
	Sources/UI/SLLibraryStore.m \
	Sources/UI/SLMainWindowController.m \
	Sources/UI/SLMainWindowController+Songs.m \
	Sources/UI/SLMainWindowController+Sources.m \
	Sources/UI/SLMainWindowController+Streams.m \
	Sources/UI/SLMainWindowController+Toolbar.m \
	Sources/UI/SLMainWindowController+MiniPlayer.m \
	Sources/UI/SLMainWindowController+FullScreen.m \
	Sources/UI/SLMainWindowController+NowPlaying.m \
	Sources/UI/SLPlaybackController.m \
	Sources/UI/SLPlayerWindow.m \
	Sources/UI/SLPodcastCenter.m \
	Sources/UI/SLPodcastSettingsPanel.m \
	Sources/UI/SLEpisodeNotesPanel.m \
	Sources/UI/SLPreferencesWindow.m \
	Sources/UI/SLPrompt.m \
	Sources/UI/SLSmartPlaylistEditor.m \
	Sources/UI/SLTagSync.m \
	Sources/UI/SLSongTableView.m \
	Sources/UI/SLStatusDisplay.m \
	Sources/UI/SLPrintView.m \
	Sources/UI/SLUndo.m \
	Sources/main.m

# Player's engine, built here from Player's own sources rather than copied:
# playback (FFmpeg and libao), the play order, tags, radio, podcasts and
# the media remote.  It is written with manual reference counting.
PLAYER_ENGINE = \
	../Player/StreamPlayer.m \
	../Player/PlayerSession.m \
	../Player/PlayerPlaybackMachine.m \
	../Player/PlayerPlaylist.m \
	../Player/PlayerAsync.m \
	../Player/PlayerMediaInfo.m \
	../Player/PlayerMediaRemote.m \
	../MediaRemote/GSMediaPlayer2.m \
	../Player/RadioStation.m \
	../Player/RadioBrowser.m \
	../Player/RadioManager.m \
	../Player/Podcast.m \
	../Player/PodcastEpisode.m \
	../Player/PodcastChapter.m \
	../Player/PodcastSearch.m \
	../Player/PodcastFeedParser.m \
	../Player/PodcastManager.m \
	../Player/PodcastLibrary.m \
	../Player/PodcastShowSettings.m \
	../Player/PodcastQueue.m \
	../Player/PodcastShowNotes.m \
	../Player/PodcastOPML.m \
	../Player/PodcastListening.m \
	../Player/PodcastNotesText.m \
	../Player/PodcastHTTP.m \
	../Player/PodcastSharedFile.m \
	../Player/PodcastPlaybackMemory.m \
	../Player/PlayerResumeStore.m

SoundLibrary_OBJC_FILES = $(SL_MODEL) $(SL_UI) $(PLAYER_ENGINE)

$(foreach f,$(SL_MODEL) $(SL_UI),$(eval $(f)_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions))
$(foreach f,$(PLAYER_ENGINE),$(eval $(f)_FILE_FLAGS += -fno-objc-arc))

# The application's own copy of the appearance metrics comes before
# Player's, which the engine sources include
ADDITIONAL_INCLUDE_DIRS += -I. -ISources/Model -ISources/Import -ISources/UI -I../Player -I../MediaRemote
ADDITIONAL_OBJCFLAGS += -Wall

#
# ItemFlow (Album Flow).  Usually installed system-wide; on CI it is built
# in the tree and not yet installed, so -L finds it either way.
#
ITEMFLOW_SRC := $(CURDIR)/../ItemFlow
ITEMFLOW_LIB := $(ITEMFLOW_SRC)/ItemFlow.framework/Versions/Current
ADDITIONAL_INCLUDE_DIRS += -I$(ITEMFLOW_SRC)
ADDITIONAL_LDFLAGS += -L$(ITEMFLOW_LIB)
ADDITIONAL_GUI_LIBS += -lItemFlow -lGL -lGLU
# ItemFlow uses libdispatch; the strict FreeBSD linker needs it named.
ADDITIONAL_GUI_LIBS += -ldispatch

#
# FFmpeg (decoding, tags) and libao (sound output)
#
ADDITIONAL_INCLUDE_DIRS += $(shell pkg-config --cflags libavformat libavcodec libavutil libswresample libswscale)
ADDITIONAL_GUI_LIBS += $(shell pkg-config --libs libavformat libavcodec libavutil libswresample libswscale)
ADDITIONAL_GUI_LIBS += $(shell pkg-config --libs ao)

#
# Xlib, to ask the window manager for full screen (_NET_WM_STATE)
#
ADDITIONAL_INCLUDE_DIRS += $(shell pkg-config --cflags x11)
ADDITIONAL_GUI_LIBS += $(shell pkg-config --libs x11)

#
# SQLite, the library's store
#
SQLITE_CFLAGS := $(shell pkg-config --cflags sqlite3 2>/dev/null)
SQLITE_LIBS := $(shell pkg-config --libs sqlite3 2>/dev/null || echo -lsqlite3)
ADDITIONAL_OBJCFLAGS += $(SQLITE_CFLAGS)
ADDITIONAL_GUI_LIBS += $(SQLITE_LIBS)

-include GNUmakefile.preamble

SoundLibrary_LANGUAGES = English German Japanese
SoundLibrary_LOCALIZED_RESOURCE_FILES = Localizable.strings

include $(GNUSTEP_MAKEFILES)/application.make

-include GNUmakefile.postamble

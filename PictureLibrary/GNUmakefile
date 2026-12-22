#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# GNUmakefile for PictureLibrary, a photo library and organizer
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

APP_NAME = PictureLibrary
PACKAGE_NAME = PictureLibrary
PictureLibrary_PRINCIPAL_CLASS = NSApplication
PictureLibrary_APPLICATION_ICON = PictureLibrary.png
PictureLibrary_RESOURCE_FILES = Resources/PictureLibrary.png Resources/PictureLibraryHelp.txt
PictureLibrary_LANGUAGES = English Japanese
PictureLibrary_LOCALIZED_RESOURCE_FILES = Localizable.strings

PL_MODEL = \
	Sources/Model/PLPhoto.m \
	Sources/Model/PLEdits.m \
	Sources/Model/PLRender.m \
	Sources/Model/PLImageInfo.m \
	Sources/Model/PLSmartRules.m \
	Sources/Model/PLFormat.m \
	Sources/Model/PLEventGrouping.m \
	Sources/Model/PLLibrary.m \
	Sources/Model/PLLibraryFolder.m \
	Sources/Model/PLDatabase.m \
	Sources/Model/PLLibraryWriter.m \
	Sources/Model/PLViewState.m \
	Sources/Model/PLPanZoom.m \
	Sources/Model/PLSlideshowTiming.m \
	Sources/Model/PLSoundtrackLibrary.m \
	Sources/Model/PLSlideshowSettings.m \
	Sources/Model/PLCameraCard.m \
	Sources/Model/PLCardImport.m

PL_UI = \
	Sources/Import/PLBitmapIO.m \
	Sources/Import/PLMainThread.m \
	Sources/Import/PLImporter.m \
	Sources/Import/PLThumbnailCache.m \
	Sources/Import/PLExporter.m \
	Sources/Import/PLCardWatcher.m \
	Sources/UI/PLAppDelegate.m \
	Sources/UI/PLGlyphs.m \
	Sources/UI/PLLayout.m \
	Sources/UI/PLImageTextCell.m \
	Sources/UI/PLPhotoGridView.m \
	Sources/UI/PLViewerView.m \
	Sources/UI/PLBars.m \
	Sources/UI/PLMainWindowController.m \
	Sources/UI/PLMainWindowController+Toolbar.m \
	Sources/UI/PLMainWindowController+Sources.m \
	Sources/UI/PLMainWindowController+Viewer.m \
	Sources/UI/PLMainWindowController+Actions.m \
	Sources/UI/PLInfoPanel.m \
	Sources/UI/PLAdjustPanel.m \
	Sources/UI/PLRatingView.m \
	Sources/UI/PLSlideshow.m \
	Sources/UI/PLSlideshowPanel.m \
	Sources/UI/PLSlideGLView.m \
	Sources/UI/PLSlideImageView.m \
	Sources/UI/PLSoundtrackPlayer.m \
	Sources/UI/PLSmartAlbumEditor.m \
	Sources/UI/PLExportPanel.m \
	Sources/UI/PLPreferencesWindow.m \
	Sources/UI/PLHelpWindow.m \
	Sources/UI/PLPrompt.m \
	Sources/UI/PLCardImportPane.m \
	Sources/main.m

# Player's engine plays the slideshow's music, built here from Player's
# own sources rather than copied: playback (FFmpeg and libao), the play
# order and the session that drives them.  It is written with manual
# reference counting.
PLAYER_ENGINE = \
	../Player/StreamPlayer.m \
	../Player/PlayerSession.m \
	../Player/PlayerPlaybackMachine.m \
	../Player/PlayerPlaylist.m \
	../Player/PlayerAsync.m

PictureLibrary_OBJC_FILES = $(PL_MODEL) $(PL_UI) $(PLAYER_ENGINE)

$(foreach f,$(PL_MODEL) $(PL_UI),$(eval $(f)_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions))
$(foreach f,$(PLAYER_ENGINE),$(eval $(f)_FILE_FLAGS += -fno-objc-arc))

# The application's own headers come before Player's
ADDITIONAL_INCLUDE_DIRS += -I. -ISources/Model -ISources/Import -ISources/UI -I../Player
ADDITIONAL_OBJCFLAGS += -Wall

#
# SQLite, the library's store (pkg-config where it is set up, else the
# plain library name)
#
SQLITE_CFLAGS := $(shell pkg-config --cflags sqlite3 2>/dev/null)
SQLITE_LIBS := $(shell pkg-config --libs sqlite3 2>/dev/null || echo -lsqlite3)
ADDITIONAL_OBJCFLAGS += $(SQLITE_CFLAGS)
ADDITIONAL_GUI_LIBS += $(SQLITE_LIBS)

#
# FFmpeg (decoding) and libao (sound output) for the engine
#
ADDITIONAL_INCLUDE_DIRS += $(shell pkg-config --cflags libavformat libavcodec libavutil libswresample libswscale ao)
ADDITIONAL_GUI_LIBS += $(shell pkg-config --libs libavformat libavcodec libavutil libswresample libswscale)
ADDITIONAL_GUI_LIBS += $(shell pkg-config --libs ao)

#
# OpenGL for the slideshow, and Xlib to ask the window manager for full
# screen (_NET_WM_STATE)
#
GL_LIBS := $(shell pkg-config --libs gl 2>/dev/null || echo -lGL)
ADDITIONAL_INCLUDE_DIRS += $(shell pkg-config --cflags gl x11 2>/dev/null)
ADDITIONAL_GUI_LIBS += $(GL_LIBS) $(shell pkg-config --libs x11 2>/dev/null || echo -lX11)

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/application.make

-include GNUmakefile.postamble

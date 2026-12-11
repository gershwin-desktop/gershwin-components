#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# GNUmakefile for PictureLibrary, a photo library and organizer
#
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
 $(error You need to set GNUSTEP_MAKEFILES before compiling!)
endif

include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

APP_NAME = PictureLibrary
PACKAGE_NAME = PictureLibrary
PictureLibrary_PRINCIPAL_CLASS = NSApplication
PictureLibrary_APPLICATION_ICON = PictureLibrary.png
PictureLibrary_RESOURCE_FILES = Resources/PictureLibrary.png Resources/PictureLibraryHelp.txt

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
	Sources/Model/PLSlideshowSettings.m

PL_UI = \
	Sources/Import/PLBitmapIO.m \
	Sources/Import/PLMainThread.m \
	Sources/Import/PLImporter.m \
	Sources/Import/PLThumbnailCache.m \
	Sources/Import/PLExporter.m \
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
	Sources/UI/PLSmartAlbumEditor.m \
	Sources/UI/PLExportPanel.m \
	Sources/UI/PLPreferencesWindow.m \
	Sources/UI/PLHelpWindow.m \
	Sources/UI/PLPrompt.m \
	Sources/main.m

PictureLibrary_OBJC_FILES = $(PL_MODEL) $(PL_UI)

$(foreach f,$(PL_MODEL) $(PL_UI),$(eval $(f)_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions))

ADDITIONAL_INCLUDE_DIRS += -I. -ISources/Model -ISources/Import -ISources/UI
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
# OpenGL for the slideshow, and Xlib to ask the window manager for full
# screen (_NET_WM_STATE)
#
GL_LIBS := $(shell pkg-config --libs gl 2>/dev/null || echo -lGL)
ADDITIONAL_INCLUDE_DIRS += $(shell pkg-config --cflags gl x11 2>/dev/null)
ADDITIONAL_GUI_LIBS += $(GL_LIBS) $(shell pkg-config --libs x11 2>/dev/null || echo -lX11)

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/application.make

-include GNUmakefile.postamble

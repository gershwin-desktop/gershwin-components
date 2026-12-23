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

APP_NAME = AppGarden
PACKAGE_NAME = AppGarden
AppGarden_PRINCIPAL_CLASS = NSApplication
AppGarden_APPLICATION_ICON = AppGarden.png

# Every source listed explicitly, no wildcards: a file that is not written
# yet fails the build here instead of silently missing a class at runtime.
AppGarden_OBJC_FILES = \
  main.m \
  Models/AGApp.m \
  Models/AGLink.m \
  Models/AGAuthor.m \
  Models/AGCatalog.m \
  Models/AGFeedParser.m \
  Models/AGCategoryNames.m \
  Models/AGLicenseFormatter.m \
  Models/AGSearchIndex.m \
  Models/AGDownloadResolver.m \
  Models/AGGridLayout.m \
  Models/AGDiscoverOrder.m \
  Models/AGRiskCategory.m \
  Models/AGRiskMatch.m \
  Models/AGRiskAdviser.m \
  Services/AGFeedLoader.m \
  Services/AGBuildCatalog.m \
  Services/AGImageCache.m \
  Services/AGInstaller.m \
  Services/AGGitHubInfo.m \
  Services/AGInstallTask.m \
  Services/AGInstallRegistry.m \
  Controllers/AGAppDelegate.m \
  Controllers/AGMainWindowController.m \
  Controllers/AGToolbar.m \
  Controllers/AGSidebarController.m \
  Controllers/AGGridViewController.m \
  Controllers/AGDetailViewController.m \
  Controllers/AGStatusBannerController.m \
  Views/AGAppCardView.m \
  Views/AGAppGridView.m \
  Views/AGInstallButton.m \
  Views/AGScreenshotView.m \
  Views/AGPlaceholderIcon.m \
  Views/AGSourceListCell.m \
  Views/AGTextFitting.m

# Both the icon and the .lproj folders live in Resources/, so the resource search
# root has to be Resources/: gnustep-make reads <root>/<lang>.lproj/<file> for
# LOCALIZED_RESOURCE_FILES, which would miss Resources/<lang>.lproj otherwise.
# The two files still land in AppGarden.app/Resources/ as before.
AppGarden_RESOURCE_FILES = \
  AppGarden.png \
  AppGarden@2x.png \
  RiskCategories.plist \
  Icons/ai.tiff Icons/astronomy.tiff Icons/audio.tiff \
  Icons/back.tiff \
  Icons/audiovideo.tiff Icons/chat.tiff Icons/database.tiff \
  Icons/development.tiff Icons/discover.tiff Icons/downloaded.tiff \
  Icons/education.tiff Icons/electronics.tiff Icons/emulator.tiff \
  Icons/engineering.tiff Icons/finance.tiff Icons/game.tiff \
  Icons/generic.tiff Icons/graphics.tiff Icons/hamradio.tiff \
  Icons/music.tiff Icons/network.tiff Icons/news.tiff \
  Icons/office.tiff Icons/photography.tiff Icons/science.tiff \
  Icons/system.tiff Icons/terminal.tiff Icons/texteditor.tiff \
  Icons/utility.tiff Icons/video.tiff Icons/videoconference.tiff \
  Icons/viewer.tiff Icons/wordprocessor.tiff
AppGarden_RESOURCE_FILES_DIR = Resources
AppGarden_LOCALIZED_RESOURCE_FILES = Localizable.strings
AppGarden_LANGUAGES = English German Japanese

# The Windows programs Bottler installs, all of them in the folder Windows:
# "gmake windows_programs=no" builds without. Run "gmake clean" when changing
# it. There is no Bottler on OpenBSD.
ifeq ($(shell uname -s),OpenBSD)
windows_programs ?= no
endif
windows_programs ?= yes
AG_ICONS = $(wildcard Resources/Icons/*.svg)
ifeq ($(windows_programs),yes)
include Windows/windows.make
endif

# Models/, Services/, Controllers/ and Views/ import their neighbours
# unqualified (e.g. "AGCatalog.h").
ADDITIONAL_OBJCFLAGS += -IModels -IServices -IControllers -IViews

# ARC throughout, matching SoftwareUpdate and PackageManager/OnDemand.
ADDITIONAL_OBJCFLAGS += -fobjc-arc -fobjc-arc-exceptions
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Wno-unused-parameter

# The PackageManager headers come in through -I/System/Library/Headers, a
# non-system include path, so clang reports every unannotated pointer in them.
# They are not ours to annotate (no edits outside this component).
ADDITIONAL_OBJCFLAGS += -Wno-nullability-completeness
ADDITIONAL_OBJCFLAGS += -I/System/Library/Headers

# Link against the installed PackageManager framework (GWAppImageDownloader);
# do not embed it. No -ldispatch: our sources never call dispatch_*, our
# objects have no undefined dispatch symbols, and libPackageManager.so carries
# its own DT_NEEDED for libdispatch.so, so it is loaded transitively - a probe
# program calling the framework links fine without -ldispatch. SoftwareUpdate
# needs it only because its own code calls dispatch_async.
ADDITIONAL_LDFLAGS += -L/System/Library/Frameworks/PackageManager.framework/Versions/1 -lPackageManager
ADDITIONAL_LDFLAGS += -Wl,-rpath,/System/Library/Frameworks/PackageManager.framework/Versions/1

AppGarden_FRAMEWORKS_DEPEND_UPON = AppKit Foundation

include $(GNUSTEP_MAKEFILES)/application.make

# The sidebar glyphs are drawn as 16-point SVGs; each TIFF carries a 16 px
# 72 dpi page and a 32 px 144 dpi page so NSImage picks a sharp bitmap at
# GSScaleFactor 1 and 2. The TIFFs are committed so that building needs no
# SVG renderer; run "gmake icons" after editing an SVG. svgconvert is built
# from this repository; ImageMagick's convert only assembles the TIFF pages,
# so only someone regenerating the icons needs it. A badge (*mark.svg) is as
# large as on the page of an application, the glyphs as in the sidebar.
.PHONY: icons
icons:
	set -e; for svg in $(AG_ICONS); do \
	  tiff=$${svg%.svg}.tiff; \
	  case $$svg in *mark.svg) one=54; two=108;; *) one=16; two=32;; esac; \
	  svgconvert -background none $$svg -resize $${one}x$${one}! $$tiff.1x.png; \
	  svgconvert -background none $$svg -resize $${two}x$${two}! $$tiff.2x.png; \
	  convert \( $$tiff.1x.png -set units PixelsPerInch -set density 72 \) \
	    \( $$tiff.2x.png -set units PixelsPerInch -set density 144 \) \
	    -type TrueColorAlpha -compress lzw -define tiff:alpha=associated $$tiff; \
	  rm -f $$tiff.1x.png $$tiff.2x.png; \
	done

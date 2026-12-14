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

GNUSTEP_SYSTEM_APPS := $(GNUSTEP_SYSTEM_APPS)/Utilities
GNUSTEP_LOCAL_APPS := $(GNUSTEP_LOCAL_APPS)/Utilities

APP_NAME = Stickies

Stickies_OBJC_FILES = \
	main.m \
	StickiesAppDelegate.m \
	StickyNoteController.m \
	StickyNoteWindow.m \
	StickyNoteView.m \
	StickyNoteDocument.m \
	StickyNoteDatabase.m \
	StickyNoteColors.m \
	StickyInfoPanel.m \
	StickyWorkArea.m

Stickies_HEADER_FILES = \
	StickiesAppDelegate.h \
	StickyNoteController.h \
	StickyNoteWindow.h \
	StickyNoteView.h \
	StickyNoteDocument.h \
	StickyNoteDatabase.h \
	StickyNoteColors.h \
	StickyInfoPanel.h \
	StickyWorkArea.h

Stickies_RESOURCE_FILES = \
	Stickies.png

ADDITIONAL_GUI_LIBS += -lX11

Stickies_LANGUAGES = English Japanese
Stickies_LOCALIZED_RESOURCE_FILES = Localizable.strings

include $(GNUSTEP_MAKEFILES)/application.make

before-install::
	mkdir -p $(GNUSTEP_APPS)

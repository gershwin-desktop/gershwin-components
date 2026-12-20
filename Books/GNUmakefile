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

APP_NAME = Books

Books_OBJC_FILES = \
	main.m \
	BooksAppDelegate.m \
	LibraryStore.m \
	LibraryBook.m \
	BookshelfController.m \
	BookshelfView.m \
	BookCoverThumbnails.m \
	BookReaderController.m \
	BooksToolbarView.m \
	ComicArchive.m \
	ComicSpread.m \
	ComicReaderController.m \
	BookPageView.m \
	BookPageTextView.m \
	BookTextSelection.m \
	BookTextExtraction.m \
	GLPageTurnView.m \
	TOCPanelController.m \
	EPUBBook.m \
	EPUBTOCEntry.m \
	EPUBArchive.m \
	EPUBParser.m \
	EPUBPageRenderer.m \
	EPUBHTMLConverter.m \
	EPUBPageLocator.m \
	EPUBAnnotation.m \
	AnnotationStore.m \
	OPDSEntry.m \
	OPDSFeedParser.m \
	OPDSBrowserController.m

Books_HEADER_FILES = \
	AppearanceMetrics.h \
	BooksAppDelegate.h \
	LibraryStore.h \
	LibraryBook.h \
	BookshelfController.h \
	BookshelfView.h \
	BookCoverThumbnails.h \
	BookReaderController.h \
	BooksToolbarView.h \
	ComicArchive.h \
	ComicSpread.h \
	ComicReaderController.h \
	BookPageView.h \
	BookPageTextView.h \
	BookTextSelection.h \
	BookTextExtraction.h \
	GLPageTurnView.h \
	TOCPanelController.h \
	EPUBBook.h \
	EPUBTOCEntry.h \
	EPUBParser.h \
	EPUBPageRenderer.h \
	EPUBHTMLConverter.h \
	EPUBPageLocator.h \
	EPUBAnnotation.h \
	AnnotationStore.h \
	OPDSEntry.h \
	OPDSFeedParser.h \
	OPDSBrowserController.h

Books_RESOURCE_FILES = \
	Books.png \
	BooksPrevious.tiff \
	BooksNext.tiff \
	BooksInfo.plist

ADDITIONAL_OBJCFLAGS += -fobjc-arc -fobjc-runtime=gnustep-2.0 -Wno-protocol
# zlib inflates the books' files; GNUstep itself links it on every system.
# libarchive reads the comic books (CBZ, CBR, CB7).
ADDITIONAL_GUI_LIBS += -lGL -lz -larchive

Books_LANGUAGES = English Japanese
Books_LOCALIZED_RESOURCE_FILES = Localizable.strings

include $(GNUSTEP_MAKEFILES)/application.make

# Register Books as the handler for .epub so double-click opens the app.
# Run as the real (desktop) user, not root: make_services writes the
# association cache into that user's ~/Library/Services, which is what the
# running Workspace actually reads.
after-install::
	-@u="$$SUDO_USER"; [ -z "$$u" ] && u=`whoami`; \
	  if [ "$$u" != "root" ]; then \
	    su "$$u" -c "/Local/Library/Tools/make_services" 2>/dev/null || true; \
	  else \
	    /Local/Library/Tools/make_services 2>/dev/null || true; \
	  fi

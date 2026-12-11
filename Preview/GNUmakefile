# Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
# SPDX-License-Identifier: BSD-2-Clause
#
# Preview.app: shows pictures and PDFs, as Preview on NeXTSTEP
# (nextbsd/nextbsd#716). Installed in the SYSTEM domain, as
# /System/Applications/Preview.app.
#
# Pictures are read by GNUstep's NSBitmapImageRep (BMP by Preview itself).
# PDFs are rendered, searched and their text read by Poppler: poppler-cpp
# (libpoppler-cpp and its headers under poppler/cpp), through PVPoppler.cc,
# the only C++ in it. zlib compresses the pictures Export writes as PDF.

ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES)
endif
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

APP_NAME = Preview
Preview_OBJC_FILES = main.m PVController.m PVViewer.m PVViews.m PVStyle.m \
	PVImage.m PVPDFDocument.m PVExport.m PVSlideshow.m PVPrint.m \
	$(PREVIEW_PDF_FILES)
Preview_CC_FILES = PVPoppler.cc
Preview_HEADER_FILES = PVController.h PVViewer.h PVViews.h PVStyle.h \
	PVImage.h PVPDFDocument.h PVExport.h PVSlideshow.h PVPoppler.h PVPrint.h \
	PVPDFObjects.h PVPDFParser.h PVPDFFile.h PVPDFWriter.h PVPageList.h \
	PVPDFOutline.h PVContents.h PVResults.h
Preview_RESOURCE_FILES = Resources/Preview.png Resources/Preview.help
Preview_APPLICATION_ICON = Preview.png
Preview_OBJCFLAGS = -Wall -Wextra -Wno-unused-parameter
Preview_CCFLAGS = -Wall -Wextra -Wno-unused-parameter -std=c++17
Preview_GUI_LIBS += -lpoppler-cpp -lz -lm

# Preview's own PDF structure reader and writer, for page editing and
# the table of contents: ARC, Foundation and zlib only (Tests/ runs them
# headless), and the views that list the contents and search results,
# also ARC.
# The rest of Preview is manual retain/release, as imported.
PREVIEW_PDF_FILES = PVPDFObjects.m PVPDFParser.m PVPDFFile.m PVPDFWriter.m \
	PVPageList.m PVPDFOutline.m PVContents.m PVResults.m
$(foreach f,$(PREVIEW_PDF_FILES),$(eval $(f)_FILE_FLAGS += -fobjc-arc))

# poppler-cpp's headers are included as <poppler/cpp/...>, so the include
# directory is the one above them. FreeBSD and OpenBSD keep packages in
# /usr/local; NextBSD's gnustep-support puts poppler-cpp in /usr.
PREVIEW_UNAME_S := $(shell uname -s)
ifeq ($(PREVIEW_UNAME_S),Linux)
  PREVIEW_PREFIX = /usr
endif
ifeq ($(PREVIEW_UNAME_S),FreeBSD)
  PREVIEW_PREFIX = /usr/local
endif
ifeq ($(PREVIEW_UNAME_S),NextBSD)
  PREVIEW_PREFIX = /usr
endif
ifeq ($(PREVIEW_UNAME_S),OpenBSD)
  PREVIEW_PREFIX = /usr/local
endif
ifneq ($(PREVIEW_PREFIX),/usr)
  ifneq ($(PREVIEW_PREFIX),)
    ADDITIONAL_INCLUDE_DIRS += -I$(PREVIEW_PREFIX)/include
    ADDITIONAL_LIB_DIRS += -L$(PREVIEW_PREFIX)/lib
  endif
endif

include $(GNUSTEP_MAKEFILES)/application.make

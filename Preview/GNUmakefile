# Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
# SPDX-License-Identifier: BSD-2-Clause
#
# Preview.app: shows pictures and PDFs. Installed in the SYSTEM domain, as
# /System/Applications/Preview.app.
#
# Pictures are read by GNUstep's NSBitmapImageRep (BMP by Preview itself).
# PDFs are rendered, searched and their text read by Poppler: poppler-cpp
# (libpoppler-cpp and its poppler-*.h headers), through PVPoppler.cc,
# the only C++ in it. zlib compresses the pictures Export writes as PDF.

ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

APP_NAME = Preview
Preview_OBJC_FILES = main.m PVController.m PVViewer.m PVViews.m PVStyle.m \
	PVImage.m PVPDFDocument.m PVExport.m PVSlideshow.m PVPrint.m \
	PVContents.m PVResults.m $(PREVIEW_PDF_FILES)
Preview_CC_FILES = PVPoppler.cc
Preview_HEADER_FILES = PVController.h PVViewer.h PVViews.h PVStyle.h \
	PVImage.h PVPDFDocument.h PVExport.h PVSlideshow.h PVPoppler.h PVPrint.h \
	PVPDFObjects.h PVPDFParser.h PVPDFFile.h PVPDFWriter.h PVPageList.h \
	PVPDFOutline.h PVContents.h PVResults.h
Preview_RESOURCE_FILES = Resources/Preview.png Resources/Preview.help
Preview_APPLICATION_ICON = Preview.png
Preview_OBJCFLAGS = -fobjc-arc -Wall -Wextra -Wno-unused-parameter
Preview_CCFLAGS = -Wall -Wextra -Wno-unused-parameter -std=c++17
Preview_GUI_LIBS += -lz -lm

# Preview's own PDF structure reader and writer, for page editing and
# the table of contents: Foundation and zlib only, so Tests/ runs them
# headless.
PREVIEW_PDF_FILES = PVPDFObjects.m PVPDFParser.m PVPDFFile.m PVPDFWriter.m \
	PVPageList.m PVPDFOutline.m

# poppler-cpp is found through pkg-config on every system: its package
# installs poppler-cpp.pc, whose flags name the directory with the
# poppler-*.h headers (under /usr on Linux and NextBSD, /usr/local on
# FreeBSD and OpenBSD), so no prefix is guessed here. Without it the build
# stops at once and names the package to install, instead of failing in
# the compiler. Cleaning needs no Poppler.
PREVIEW_CLEANING := $(filter clean distclean,$(MAKECMDGOALS))
PREVIEW_HAS_POPPLER := $(shell pkg-config --exists poppler-cpp 2>/dev/null && echo yes)
ifeq ($(PREVIEW_CLEANING),)
  ifneq ($(PREVIEW_HAS_POPPLER),yes)
    $(error Preview needs poppler-cpp (Poppler's C++ library and headers). Install it: Debian, Ubuntu, Devuan, Zorin: libpoppler-cpp-dev; Arch, Artix, Manjaro: poppler; Void: poppler-cpp-devel; FreeBSD, GhostBSD, NextBSD: poppler; OpenBSD: poppler)
  endif
endif
ADDITIONAL_CCFLAGS += $(shell pkg-config --cflags poppler-cpp 2>/dev/null)
Preview_GUI_LIBS += $(shell pkg-config --libs poppler-cpp 2>/dev/null)

include $(GNUSTEP_MAKEFILES)/application.make

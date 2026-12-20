include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_BookshelfLayout t_CoverThumbnails

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_CPPFLAGS += -I../..

t_BookshelfLayout_OBJC_FILES = t_BookshelfLayout.m ../../BookshelfView.m ../../BookCoverThumbnails.m ../../ComicArchive.m
t_CoverThumbnails_OBJC_FILES = t_CoverThumbnails.m ../../BookCoverThumbnails.m

-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/test-tool.make

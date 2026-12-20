include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_ComicArchive t_ComicSpread

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_CPPFLAGS += -I../..

t_ComicArchive_OBJC_FILES = t_ComicArchive.m ../../ComicArchive.m
t_ComicSpread_OBJC_FILES = t_ComicSpread.m ../../ComicSpread.m

-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/test-tool.make

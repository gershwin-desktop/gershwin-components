# __GENERATED__ makefile marker
#

include $(GNUSTEP_MAKEFILES)/common.make
-include ../GNUmakefile.super

GNUSTEP_OBJ_DIR=./obj

TEST_TOOL_NAME =  t_SLCovers t_SLEqualizer t_SLFormat t_SLLibrary t_SLLibraryFormat t_SLLoudness t_SLOrganizer t_SLPlayOrder t_SLPlayRules t_SLPlaylistFiles t_SLPodcastDownloads t_SLPrintout t_SLSmartRules t_SLSongList t_SLStatusDisplay t_SLTagWriter t_SLTrash t_SLViewState

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework

ifeq ($(gcov),yes)
ADDITIONAL_OBJCFLAGS += -ftest-coverage -fprofile-arcs
ADDITIONAL_OBJCCFLAGS += -ftest-coverage -fprofile-arcs
ADDITIONAL_LDFLAGS += -ftest-coverage -fprofile-arcs
ADDITIONAL_TOOL_LIBS+=-lgcov
endif

ADDITIONAL_OBJCFLAGS += -Wno-deprecated
ADDITIONAL_OBJCCFLAGS += -Wno-deprecated


t_SLCovers_OBJC_FILES=t_SLCovers.m
t_SLEqualizer_OBJC_FILES=t_SLEqualizer.m
t_SLFormat_OBJC_FILES=t_SLFormat.m
t_SLLibrary_OBJC_FILES=t_SLLibrary.m
t_SLLibraryFormat_OBJC_FILES=t_SLLibraryFormat.m
t_SLLoudness_OBJC_FILES=t_SLLoudness.m
t_SLOrganizer_OBJC_FILES=t_SLOrganizer.m
t_SLPlayOrder_OBJC_FILES=t_SLPlayOrder.m
t_SLPlayRules_OBJC_FILES=t_SLPlayRules.m
t_SLPlaylistFiles_OBJC_FILES=t_SLPlaylistFiles.m
t_SLPodcastDownloads_OBJC_FILES=t_SLPodcastDownloads.m
t_SLPrintout_OBJC_FILES=t_SLPrintout.m
t_SLSmartRules_OBJC_FILES=t_SLSmartRules.m
t_SLSongList_OBJC_FILES=t_SLSongList.m
t_SLStatusDisplay_OBJC_FILES=t_SLStatusDisplay.m
t_SLTagWriter_OBJC_FILES=t_SLTagWriter.m
t_SLTrash_OBJC_FILES=t_SLTrash.m
t_SLViewState_OBJC_FILES=t_SLViewState.m

-include GNUmakefile.preamble
-include make-check.mak
include $(GNUSTEP_MAKEFILES)/test-tool.make
-include GNUmakefile.postamble

after-clean::
	rm -f core core.* *.core \
	test_*.out test_*.err \
	tests.log tests.sum oldtests.log oldtests.sum


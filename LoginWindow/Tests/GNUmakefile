# __GENERATED__ makefile marker
#

include $(GNUSTEP_MAKEFILES)/common.make
-include ../GNUmakefile.super

GNUSTEP_OBJ_DIR=./obj

TEST_TOOL_NAME =  t_AutoLogin t_CJKFont t_ConsoleSession t_LanguageNames t_LocalLogin t_LoginDaemons

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework

ifeq ($(gcov),yes)
ADDITIONAL_OBJCFLAGS += -ftest-coverage -fprofile-arcs
ADDITIONAL_OBJCCFLAGS += -ftest-coverage -fprofile-arcs
ADDITIONAL_LDFLAGS += -ftest-coverage -fprofile-arcs
ADDITIONAL_TOOL_LIBS+=-lgcov
endif

ADDITIONAL_OBJCFLAGS += -Wno-deprecated
ADDITIONAL_OBJCCFLAGS += -Wno-deprecated


t_AutoLogin_OBJC_FILES=t_AutoLogin.m
t_CJKFont_OBJC_FILES=t_CJKFont.m
t_ConsoleSession_OBJC_FILES=t_ConsoleSession.m
t_LanguageNames_OBJC_FILES=t_LanguageNames.m
t_LocalLogin_OBJC_FILES=t_LocalLogin.m
t_LoginDaemons_OBJC_FILES=t_LoginDaemons.m

-include GNUmakefile.preamble
-include make-check.mak
include $(GNUSTEP_MAKEFILES)/test-tool.make
-include GNUmakefile.postamble

after-clean::
	rm -f core core.* *.core \
	test_*.out test_*.err \
	tests.log tests.sum oldtests.log oldtests.sum


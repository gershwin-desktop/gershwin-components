#
# Headless unit tests for Bottler's parsing classes, without network and
# without Wine.  Build with "gmake", then run each ./obj/t_* tool here.
#
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_BTProgramFile t_BTProgramFolder t_BTPartScript t_BTPartMatcher \
	t_BTManifest t_BTCatalog t_BTDotNetRuntime t_BTLinuxLayer t_BTLoaderNames \
	t_Translations

# As a system folder, because its header compares signed with unsigned numbers.
ADDITIONAL_CPPFLAGS += -isystem $(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra

t_Translations_OBJC_FILES = t_Translations.m

t_BTLinuxLayer_OBJC_FILES = t_BTLinuxLayer.m ../../BTLinuxLayer.m

t_BTLoaderNames_OBJC_FILES = t_BTLoaderNames.m

t_BTProgramFile_OBJC_FILES = t_BTProgramFile.m ../../BTProgramFile.m
t_BTProgramFile_TOOL_LIBS += -lz

t_BTDotNetRuntime_OBJC_FILES = t_BTDotNetRuntime.m ../../BTDotNetRuntime.m ../../BTProgramFile.m
t_BTDotNetRuntime_TOOL_LIBS += -lz

t_BTProgramFolder_OBJC_FILES = t_BTProgramFolder.m ../../BTProgramFolder.m ../../BTProgramFile.m
t_BTProgramFolder_TOOL_LIBS += -lz

# The file reader names the architectures.
t_BTPartScript_OBJC_FILES = t_BTPartScript.m ../../BTPartScript.m ../../BTProgramFile.m
t_BTPartScript_TOOL_LIBS += -lz

t_BTPartMatcher_OBJC_FILES = t_BTPartMatcher.m ../../BTPartMatcher.m ../../BTPartScript.m \
	../../BTProgramFile.m
t_BTPartMatcher_TOOL_LIBS += -lz

t_BTManifest_OBJC_FILES = t_BTManifest.m ../../BTManifest.m ../../BTYAMLReader.m

# libcrypto has the checksum, as for the Wine download.
t_BTCatalog_OBJC_FILES = t_BTCatalog.m ../../BTCatalog.m ../../BTZipFile.m ../../BTYAMLReader.m
t_BTCatalog_TOOL_LIBS += -lsqlite3 -lcrypto -lz

include $(GNUSTEP_MAKEFILES)/test-tool.make

# Objects of the sources two folders up land here, outside obj.
after-clean::
	rm -f *.m.o *.m.d

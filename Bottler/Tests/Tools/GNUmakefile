#
# Developer tools for Bottler's parsing classes.  Never installed: run
# ./obj/btinspect from here.
#
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TOOL_NAME = btinspect
btinspect_OBJC_FILES = btinspect.m ../../BTProgramFile.m ../../BTProgramFolder.m \
	../../BTPartScript.m ../../BTPartMatcher.m ../../BTYAMLReader.m ../../BTManifest.m \
	../../BTCatalog.m ../../BTZipFile.m
btinspect_TOOL_LIBS += -lsqlite3 -lcrypto -lz

ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra

include $(GNUSTEP_MAKEFILES)/tool.make

install uninstall::
	@echo "btinspect is a developer tool and is not installed" >&2; exit 1

# Objects of the sources two folders up land here, outside obj.
after-clean::
	rm -f *.m.o *.m.d

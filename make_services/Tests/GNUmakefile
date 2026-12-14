include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_SystemDefaults t_DocumentIconChoice t_AppImageReader

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I..
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Wno-unused-parameter

t_SystemDefaults_OBJC_FILES = t_SystemDefaults.m ../SystemDefaults.m
../SystemDefaults.m_FILE_FLAGS += -fobjc-arc
t_DocumentIconChoice_OBJC_FILES = t_DocumentIconChoice.m ../DocumentIconChoice.m
../DocumentIconChoice.m_FILE_FLAGS += -fobjc-arc
t_AppImageReader_OBJC_FILES = t_AppImageReader.m ../AppImageReader.m

# The same check as make_services' own: without libsquashfs the AppImage
# test only says SKIP.
SQUASHFS_AVAILABLE := $(shell echo '#include <sqfs/predef.h>' | $(CC) -fsyntax-only -x c - 2>/dev/null && echo YES)
ifeq ($(SQUASHFS_AVAILABLE),YES)
t_AppImageReader_OBJCFLAGS += -DHAVE_LIBSQUASHFS=1
t_AppImageReader_TOOL_LIBS += -lsquashfs
endif

include $(GNUSTEP_MAKEFILES)/test-tool.make

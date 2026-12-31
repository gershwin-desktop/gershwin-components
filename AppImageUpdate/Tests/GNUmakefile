include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

# t_Updater and t_Installer run Helper/obj/zsync2-update and range_server.py, so build the
# application first.
TEST_TOOL_NAME = t_ZsyncHeader t_AppImage t_UpdateSource t_Request t_Signature t_Updater t_Installer

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
# ObjectTesting needs manual retain/release, the sources tested ARC.
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Wno-unused-parameter

# The sources of this tree are compiled in. They are named without their
# directory and found through vpath, so that no object leaves obj/.
vpath %.m .. ../../Libraries/CatalogTaskUI
ADDITIONAL_INCLUDE_DIRS += -I.. -I../../Libraries/CatalogTaskUI

ARC_SOURCES := $(wildcard ../AU*.m)
$(foreach f,$(ARC_SOURCES),$(eval $(f)_FILE_FLAGS += -fobjc-arc))

CORE = AUError.m AUZsyncHeader.m AUAppImage.m
t_ZsyncHeader_OBJC_FILES = t_ZsyncHeader.m AUError.m AUZsyncHeader.m
t_AppImage_OBJC_FILES = t_AppImage.m AUAppImage.m
t_UpdateSource_OBJC_FILES = t_UpdateSource.m AUError.m AUUpdateSource.m
t_Request_OBJC_FILES = t_Request.m $(CORE) AURequest.m
t_Signature_OBJC_FILES = t_Signature.m $(CORE) AUHelper.m AUSignature.m BWToolPath.m
t_Updater_OBJC_FILES = t_Updater.m $(CORE) AURequest.m AUUpdateSource.m AUHelper.m \
	AUSignature.m AUInstaller.m AUUpdater.m BWToolPath.m
t_Installer_OBJC_FILES = t_Installer.m $(CORE) AURequest.m AUUpdateSource.m AUHelper.m \
	AUSignature.m AUInstaller.m AUUpdater.m BWToolPath.m

include $(GNUSTEP_MAKEFILES)/test-tool.make

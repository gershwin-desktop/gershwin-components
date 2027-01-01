#
# Unit tests for the windows that accompany one installation, with a
# stand-in for the task.  Build with "gmake", then run each ./obj/t_* tool
# here; t_TaskController needs DISPLAY set to a private Xvfb.
#
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_Question t_TaskProgress t_TaskController

# As a system folder, because its header compares signed with unsigned numbers.
ADDITIONAL_CPPFLAGS += -isystem $(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_OBJCFLAGS += -Wall -Wextra
# Where NextBSD keeps X11.
ifneq ($(wildcard /usr/X11/lib),)
 ADDITIONAL_LIB_DIRS += -L/usr/X11/lib
endif

# Sources are named without their directory and found through vpath: with a
# "../../" path each object would be written outside obj/, where "make clean"
# never removes it.
vpath %.m ../.. ../../Launcher ../../../Libraries/CatalogTaskUI
vpath %.c ../../Layers/Registry
ADDITIONAL_INCLUDE_DIRS += -I../.. -I../../Launcher -I../../Layers/Registry -I../../../Libraries/CatalogTaskUI

t_TaskProgress_OBJC_FILES = t_TaskProgress.m BTTaskProgress.m BWProgressEstimate.m

INSTALLATION_FILES = BTInstallation.m BTLinuxLayer.m BTProgramNeighbors.m BTZipFile.m BTInstallerRun.m BTHangWatch.m BTWindowProcess.m BTDotNetRuntime.m BTProcessList.m BTInstalledPrograms.m BTShortcut.m \
	BTDocumentTypes.m BTDocumentIcons.m BTIconFile.m BTProgramFile.m BTProgramFolder.m BTBundleWriter.m \
	BTPrefix.m BTLog.m BTRegistryText.m BTWineLinks.m BTWineStore.m BTLayeredStore.m BTAdministrator.m BTLayeredPrefix.m BTLayerFiles.m BTFolderLock.m BTDownload.m BWToolPath.m \
	BTPartInstaller.m BTPartMatcher.m BTPartScript.m BTCatalogStore.m BTCatalog.m BTManifest.m \
	BTYAMLReader.m BWCachedDownload.m
t_Question_OBJC_FILES = t_Question.m BTQuestion.m BTDownloadSize.m $(INSTALLATION_FILES)
t_Question_C_FILES = registry.c
t_Question_TOOL_LIBS += -lX11 -lcrypto -lz -lsqlite3

t_TaskController_OBJC_FILES = t_TaskController.m BTStandInTask.m BTTaskController.m BTQuestion.m BTQuestionPanel.m BTTaskProgress.m \
	BWProgressEstimate.m BWProgressPanel.m BWProgressRow.m BWLogWindowController.m \
	BTTask.m BTSettings.m BTDownloadSize.m BTFontRules.m BTTestedPrograms.m $(INSTALLATION_FILES)
t_TaskController_C_FILES = registry.c
t_TaskController_TOOL_LIBS += -lgnustep-gui -lX11 -lcrypto -lz -lsqlite3

include $(GNUSTEP_MAKEFILES)/test-tool.make

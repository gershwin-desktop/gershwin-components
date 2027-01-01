#
# Headless unit tests for the part of Bottler that makes and keeps an
# application's Windows folder, without the Internet and without Wine.
# Build with "gmake", then run each ./obj/t_* tool here.
#
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TEST_TOOL_NAME = t_WineLinks t_WineStore t_RegistryText t_Prefix t_BundleWriter t_DocumentTypes \
	t_IconFile t_DocumentIcons t_DesktopRequests t_Shortcut t_InstalledPrograms \
	t_InstallerRun t_Installation t_CommandLine t_ZipFile \
	t_TestedPrograms t_PartInstaller t_DownloadMark t_FontRules t_Layered t_LayerFiles t_ProgramEnd \
	t_ProgramNeighbors t_Log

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
vpath %.m ../.. ../../Launcher ../../../Libraries/CatalogTaskUI ../../../SoundLibrary/Tests/Support
vpath %.c ../../Layers/Registry
ADDITIONAL_INCLUDE_DIRS += -I../.. -I../../Launcher -I../../Layers/Registry -I../../../Libraries/CatalogTaskUI -I../../../SoundLibrary/Tests/Support

t_WineLinks_OBJC_FILES = t_WineLinks.m BTWineLinks.m

t_WineStore_OBJC_FILES = t_WineStore.m BTPrefix.m BTLog.m BTRegistryText.m BTWineLinks.m BTWineStore.m BTLayeredStore.m BTAdministrator.m BTLayeredPrefix.m BTLayerFiles.m BTFolderLock.m BTDownload.m BWToolPath.m TestHTTPServer.m
t_WineStore_C_FILES = registry.c
t_WineStore_TOOL_LIBS += -lcrypto

t_RegistryText_OBJC_FILES = t_RegistryText.m BTRegistryText.m

t_Prefix_OBJC_FILES = t_Prefix.m BTPrefix.m BTLog.m BTRegistryText.m BTWineLinks.m BTLaunchArguments.m

t_DocumentTypes_OBJC_FILES = t_DocumentTypes.m BTDocumentTypes.m BTRegistryText.m BTShortcut.m

t_IconFile_OBJC_FILES = t_IconFile.m BTIconFile.m BTProgramFile.m
t_IconFile_TOOL_LIBS += -lz

t_DocumentIcons_OBJC_FILES = t_DocumentIcons.m BTDocumentIcons.m BTDocumentTypes.m BTIconFile.m \
	BTPrefix.m BTLog.m BTProgramFile.m BTRegistryText.m BTShortcut.m BTWineLinks.m
t_DocumentIcons_TOOL_LIBS += -lz

t_DesktopRequests_OBJC_FILES = t_DesktopRequests.m BTDesktopRequests.m

t_TestedPrograms_OBJC_FILES = t_TestedPrograms.m BTTestedPrograms.m BTPartMatcher.m BTPartScript.m BTProgramFile.m
t_TestedPrograms_TOOL_LIBS += -lz

t_DownloadMark_OBJC_FILES = t_DownloadMark.m BTDownloadMark.m

t_FontRules_OBJC_FILES = t_FontRules.m BTFontRules.m

t_Shortcut_OBJC_FILES = t_Shortcut.m BTShortcut.m

t_InstalledPrograms_OBJC_FILES = t_InstalledPrograms.m BTInstalledPrograms.m BTShortcut.m \
	BTDocumentTypes.m BTRegistryText.m

t_ProgramEnd_OBJC_FILES = t_ProgramEnd.m BTProgramEnd.m BTProcessList.m

t_InstallerRun_OBJC_FILES = t_InstallerRun.m BTInstallerRun.m BTHangWatch.m BTWindowProcess.m BTProcessList.m \
	BTPrefix.m BTLog.m BTRegistryText.m BTShortcut.m BTWineLinks.m
t_InstallerRun_TOOL_LIBS += -lX11

INSTALLATION_FILES = BTInstallation.m BTLinuxLayer.m BTProgramNeighbors.m BTZipFile.m BTInstallerRun.m BTHangWatch.m BTWindowProcess.m BTDotNetRuntime.m BTProcessList.m BTInstalledPrograms.m BTShortcut.m \
	BTDocumentTypes.m BTDocumentIcons.m BTIconFile.m BTProgramFile.m BTProgramFolder.m BTBundleWriter.m \
	BTPrefix.m BTLog.m BTRegistryText.m BTWineLinks.m BTWineStore.m BTLayeredStore.m BTAdministrator.m BTLayeredPrefix.m BTLayerFiles.m BTFolderLock.m BTDownload.m BWToolPath.m \
	BTPartInstaller.m BTPartMatcher.m BTPartScript.m BTCatalogStore.m BTCatalog.m BTManifest.m \
	BTYAMLReader.m BWCachedDownload.m
t_Installation_OBJC_FILES = t_Installation.m $(INSTALLATION_FILES)
t_Installation_C_FILES = registry.c
t_Installation_TOOL_LIBS += -lX11 -lcrypto -lz -lsqlite3

t_ProgramNeighbors_OBJC_FILES = t_ProgramNeighbors.m $(INSTALLATION_FILES)
t_ProgramNeighbors_C_FILES = registry.c
t_ProgramNeighbors_TOOL_LIBS += -lX11 -lcrypto -lz -lsqlite3

t_PartInstaller_OBJC_FILES = t_PartInstaller.m TestHTTPServer.m $(INSTALLATION_FILES)
t_PartInstaller_C_FILES = registry.c
t_PartInstaller_TOOL_LIBS += -lX11 -lcrypto -lz -lsqlite3

t_CommandLine_OBJC_FILES = t_CommandLine.m BTCommandLine.m BTProgramEnd.m BTQuestion.m BTTask.m BTSettings.m BTDownloadSize.m BTFontRules.m BTTestedPrograms.m $(INSTALLATION_FILES)
t_CommandLine_C_FILES = registry.c
t_CommandLine_TOOL_LIBS += -lX11 -lcrypto -lz -lsqlite3

t_Layered_OBJC_FILES = t_Layered.m TestHTTPServer.m $(INSTALLATION_FILES)
t_Layered_C_FILES = registry.c
t_Layered_TOOL_LIBS += -lX11 -lcrypto -lz -lsqlite3

t_LayerFiles_OBJC_FILES = t_LayerFiles.m BTLayerFiles.m BTPrefix.m BTLog.m BTRegistryText.m BTWineLinks.m

t_Log_OBJC_FILES = t_Log.m BTLog.m BTDownload.m BWToolPath.m TestHTTPServer.m
t_Log_TOOL_LIBS += -lcrypto

t_ZipFile_OBJC_FILES = t_ZipFile.m BTZipFile.m
t_ZipFile_TOOL_LIBS += -lz

t_BundleWriter_OBJC_FILES = t_BundleWriter.m BTBundleWriter.m

include $(GNUSTEP_MAKEFILES)/test-tool.make

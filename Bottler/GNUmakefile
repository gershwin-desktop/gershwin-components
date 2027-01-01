# sudo drops GNUSTEP_MAKEFILES and the PATH to the GNUstep tools.
ifeq ($(GNUSTEP_MAKEFILES),)
 export PATH := $(PATH):/System/Library/Tools
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := /System/Library/Makefiles
endif
export GNUSTEP_MAKEFILES
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM


APP_NAME = Bottler

Bottler_OBJC_FILES = \
	main.m \
	BTAdministrator.m \
	BTApplication.m \
	BTBundleWriter.m \
	BTCatalog.m \
	BTCatalogStore.m \
	BTCommandLine.m \
	BTDocumentIcons.m \
	BTDocumentTypes.m \
	BTDotNetRuntime.m \
	BTDownload.m \
	BTDownloadMark.m \
	BTFolderLock.m \
	BTFontRules.m \
	BTHangWatch.m \
	BTIconFile.m \
	BTInstallation.m \
	BTInstalledPrograms.m \
	BTInstallerRun.m \
	BTLayeredPrefix.m \
	BTLayerFiles.m \
	BTLayeredStore.m \
	BTListController.m \
	BTListFilter.m \
	BTListNames.m \
	BTLinuxLayer.m \
	BTLog.m \
	BTSizeLookup.m \
	BTDownloadSize.m \
	BTManifest.m \
	BTNativePrograms.m \
	BTPartInstaller.m \
	BTPartMatcher.m \
	BTPartScript.m \
	BTPrefix.m \
	BTPreferencesController.m \
	BTProcessList.m \
	BTProgramDescriptions.m \
	BTProgramEnd.m \
	BTProgramFile.m \
	BTProgramFolder.m \
	BTQuestion.m \
	BTQuestionPanel.m \
	BTRegistryText.m \
	BTSettings.m \
	BTShortcut.m \
	BTTask.m \
	BTTaskController.m \
	BTTaskProgress.m \
	BTTestedPrograms.m \
	BTWineLinks.m \
	BTWineStore.m \
	BTYAMLReader.m \
	BTZipFile.m \
	BTProgramNeighbors.m \
	Launcher/BTWindowProcess.m

Bottler_C_FILES = Layers/Registry/registry.c

# The build-tree directory comes first so an uninstalled build links the
# library it was built with; only the linker flags come before the system's
# own directories.
ADDITIONAL_INCLUDE_DIRS += -ILauncher -ILayers/Registry -I../Libraries/CatalogTaskUI
ADDITIONAL_LDFLAGS += -L../Libraries/CatalogTaskUI/obj
ADDITIONAL_GUI_LIBS += -lCatalogTaskUI -lcrypto -lz -lsqlite3 -lX11
ADDITIONAL_OBJCFLAGS += -Wall -Wextra
# Where NextBSD keeps X11.
ifneq ($(wildcard /usr/X11/lib),)
 ADDITIONAL_LIB_DIRS += -L/usr/X11/lib
endif

Bottler_APPLICATION_ICON = Bottler.png

Bottler_RESOURCE_FILES = \
	Resources/Bottler.png \
	Resources/Dependencies.plist \
	Resources/Fonts.plist \
	Resources/Libraries.plist \
	Resources/Libraries.sites \
	Resources/PartRules.plist \
	Resources/TestedPrograms.plist \
	Resources/Wine.plist \
	Resources/English.lproj \
	Resources/German.lproj \
	Resources/Japanese.lproj \
	Launcher/obj/BottlerLauncher

include $(GNUSTEP_MAKEFILES)/application.make

# Every application Bottler makes gets a copy of this program and folder.
before-all::
	$(MAKE) -C Launcher
	$(MAKE) -C Layers/Loader obj/loader

after-all::
	mkdir -p Bottler.app/Resources/WindowsMenus
	cp Layers/Loader/obj/loader Bottler.app/Resources/loader
	cp WindowsMenus/Built/* Bottler.app/Resources/WindowsMenus/

after-clean::
	$(MAKE) -C Launcher clean
	$(MAKE) -C Layers/Loader clean

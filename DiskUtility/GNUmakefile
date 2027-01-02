# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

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

GNUSTEP_SYSTEM_APPS := $(GNUSTEP_SYSTEM_APPS)/Utilities
GNUSTEP_LOCAL_APPS := $(GNUSTEP_LOCAL_APPS)/Utilities

APP_NAME = DiskUtility
VERSION = 1.0

# Flat #import across the tree: every source dir is on the include path
ADDITIONAL_INCLUDE_DIRS = \
	-ISources \
	-ISources/Application \
	-ISources/Controllers \
	-ISources/Views \
	-ISources/Models \
	-ISources/Services \
	-ISources/Operations \
	-ISources/Backend \
	-ISources/Backend/Libraries \
	-ISources/Backend/Parsers \
	-ISources/Backend/Linux \
	-ISources/Backend/FreeBSD \
	-ISources/Backend/OpenBSD \
	-ISources/Backend/NetBSD \
	-ISources/Backend/ZFS \
	-ISources/Utilities \
	-I.

ADDITIONAL_OBJCFLAGS = -Wall -Wextra -O2 -fobjc-runtime=gnustep-2.0 -fobjc-arc -fobjc-arc-exceptions -Wno-unused-parameter

# Direct-link libraries approved by LIBRARIES.md sections 1-2 and 25.
# Availability is probed once here; the wrappers in
# Sources/Backend/Libraries degrade to explicit unavailable stubs when a
# library is missing, so lean systems still build the full app.
HAVE_LIBBLKID := $(shell test -f /usr/include/blkid/blkid.h && echo yes)
HAVE_LIBMOUNT := $(shell test -f /usr/include/libmount/libmount.h && echo yes)
HAVE_LIBEXT2FS := $(shell test -f /usr/include/ext2fs/ext2fs.h && echo yes)
HAVE_LIBFDISK := $(shell test -f /usr/include/libfdisk/libfdisk.h && echo yes)
# pkg-config module ships as libarchive.pc, not archive.pc
HAVE_LIBARCHIVE := $(shell pkg-config --exists libarchive 2>/dev/null && echo yes)

ifneq ($(HAVE_LIBBLKID),)
HAVE_LIBBLKID_FLAG := -DHAVE_LIBBLKID
LIBS_FOR_APPROVED_LIBRARIES += -lblkid
endif
ifneq ($(HAVE_LIBMOUNT),)
HAVE_LIBMOUNT_FLAG := -DHAVE_LIBMOUNT
LIBS_FOR_APPROVED_LIBRARIES += -lmount
endif
ifneq ($(HAVE_LIBEXT2FS),)
HAVE_LIBEXT2FS_FLAG := -DHAVE_LIBEXT2FS
LIBS_FOR_APPROVED_LIBRARIES += -lext2fs -lcom_err
endif
ifneq ($(HAVE_LIBFDISK),)
HAVE_LIBFDISK_FLAG := -DHAVE_LIBFDISK
LIBS_FOR_APPROVED_LIBRARIES += -lfdisk
endif
ifneq ($(HAVE_LIBARCHIVE),)
HAVE_LIBARCHIVE_FLAG := -DHAVE_LIBARCHIVE
LIBS_FOR_APPROVED_LIBRARIES += -larchive
endif
# Only NextBSD ships DiskArbitration; there disk events come from
# diskarbitrationd through Filer's gw-diskarb tool instead of devd.
ifneq ($(wildcard /usr/include/DiskArbitration/DiskArbitration.h),)
HAVE_DISKARBITRATION_FLAG := -DDU_HAVE_DISKARBITRATION
endif

# The Sources/Backend/Libraries wrappers below compile unconditionally;
# their HAVE_LIB* guards decide between real code and unavailable stubs.

DiskUtility_OBJC_FILES = \
	Sources/main.m \
	Sources/Application/DUApplicationDelegate.m \
	Sources/Application/DUPreferencesController.m \
	Sources/Controllers/DUMainWindowController.m \
	Sources/Controllers/DUDeviceBrowserController.m \
	Sources/Controllers/DUOperationController.m \
	Sources/Controllers/DUInformationController.m \
	Sources/Controllers/DUFirstAidViewController.m \
	Sources/Controllers/DUEraseViewController.m \
	Sources/Controllers/DUNewImageController.m \
	Sources/Controllers/DUImagePanelController.m \
	Sources/Controllers/DUPartitionViewController.m \
	Sources/Controllers/DURestoreViewController.m \
	Sources/Controllers/DUVolumesViewController.m \
	Sources/Controllers/DUSnapshotsViewController.m \
	Sources/Controllers/DURAIDViewController.m \
	Sources/Controllers/DUPasswordPanel.m \
	Sources/Views/DUDeviceCell.m \
	Sources/Views/DUDeviceOutlineView.m \
	Sources/Views/DUDiskMapView.m \
	Sources/Views/DUPoolMapView.m \
	Sources/Views/DUSplitView.m \
	Sources/Views/DUOperationLogView.m \
	Sources/Views/DUIcons.m \
	Sources/Views/DUPaneView.m \
	Sources/Models/DUStorageObject.m \
	Sources/Models/DUStorageDevice.m \
	Sources/Models/DUPartition.m \
	Sources/Models/DUStorageVolume.m \
	Sources/Models/DUOpticalMedia.m \
	Sources/Models/DUDiskImage.m \
	Sources/Models/DURAIDSet.m \
	Sources/Models/DUZFSPool.m \
	Sources/Models/DUZFSVolume.m \
	Sources/Models/DUStorageCapabilities.m \
	Sources/Models/DUPartitionLayout.m \
	Sources/Models/DUPartitionPlan.m \
	Sources/Services/DUStorageManager.m \
	Sources/Services/DUOperationManager.m \
	Sources/Services/DUDeviceEventSource.m \
	Sources/Services/DUFiler.m \
	Sources/Services/DUWorkspaceNotifier.m \
	Sources/Services/DUDeviceMonitor.m \
	Sources/Services/DUAuthorizationManager.m \
	Sources/Services/DUImageService.m \
	Sources/Services/DUNotifications.m \
	Sources/Operations/DUOperation.m \
	Sources/Operations/DUVerifyOperation.m \
	Sources/Operations/DURepairOperation.m \
	Sources/Operations/DUEraseOperation.m \
	Sources/Operations/DUPartitionOperation.m \
	Sources/Operations/DURestoreOperation.m \
	Sources/Operations/DURAIDOperation.m \
	Sources/Operations/DUCreateImageOperation.m \
	Sources/Operations/DUConvertImageOperation.m \
	Sources/Operations/DUResizeImageOperation.m \
	Sources/Operations/DUBurnOperation.m \
	Sources/Operations/DUBlankDiscOperation.m \
	Sources/Operations/DUVerifyDiscOperation.m \
	Sources/Operations/DUImageOperation.m \
	Sources/Operations/DUZFSOperation.m \
	Sources/Utilities/DUErrors.m \
	Sources/Utilities/DUProcessRunner.m \
	Sources/Utilities/DUParsing.m \
	Sources/Utilities/DUSHA256.m \
	Sources/Utilities/DURepairPermissionsTool.m \
	Sources/Backend/DUStorageBackend.m \
	Sources/Backend/DUFATFormat.m \
	Sources/Backend/DUMountTable.m \
	Sources/Backend/DUMockStorageBackend.m \
	Sources/Backend/DUBackendFactory.m \
	Sources/Backend/Libraries/DUBlkidLibrary.m \
	Sources/Backend/Libraries/DUMountLibrary.m \
	Sources/Backend/Libraries/DUExt2Library.m \
	Sources/Backend/Libraries/DUArchiveLibrary.m \
	Sources/Backend/Libraries/DUFdiskLibrary.m \
	Sources/Backend/Parsers/DULsblkParser.m \
	Sources/Backend/Parsers/DUBlkidParser.m \
	Sources/Backend/Parsers/DUFreeBSDGEOMParser.m \
	Sources/Backend/Parsers/DUOpenBSDDisklabelParser.m \
	Sources/Backend/Parsers/DUNetBKSDisklabelParser.m \
	Sources/Backend/Parsers/DUPartitionTableParser.m \
	Sources/Backend/Parsers/DUPartitionTypeNames.m \
	Sources/Backend/Linux/DULinuxStorageBackend.m \
	Sources/Backend/Linux/DULinuxDeviceDiscovery.m \
	Sources/Backend/Linux/DULinuxEjectedDisks.m \
	Sources/Backend/Linux/DULinuxUserMount.m \
	Sources/Backend/Linux/DULinuxPartitionTool.m \
	Sources/Backend/Linux/DULinuxFilesystemTool.m \
	Sources/Backend/Linux/DULinuxImageTool.m \
	Sources/Backend/FreeBSD/DUFreeBSDStorageBackend.m \
	Sources/Backend/FreeBSD/DUFreeBSDDeviceDiscovery.m \
	Sources/Backend/FreeBSD/DUFreeBSDGEOMAdapter.m \
	Sources/Backend/OpenBSD/DUOpenBSDStorageBackend.m \
	Sources/Backend/OpenBSD/DUOpenBSDDeviceDiscovery.m \
	Sources/Backend/NetBSD/DUNetBSDStorageBackend.m \
	Sources/Backend/NetBSD/DUNetBSDDeviceDiscovery.m \
	Sources/Backend/ZFS/DUZFSAction.m \
	Sources/Backend/ZFS/DUZFSParser.m \
	Sources/Backend/ZFS/DUZFSStorageBackend.m \
	Sources/Backend/ZFS/DUZFSStorageBackend+Actions.m \
	Sources/Backend/ZFS/DUZFSStorageBackend+Pools.m \
	Sources/Backend/ZFS/DUZFSStorageBackend+Volumes.m

# The icons and the .lproj folders live in Resources/, so that is the
# resource search root: gnustep-make reads <root>/<lang>.lproj/<file> for
# LOCALIZED_RESOURCE_FILES. The files still land flat in
# DiskUtility.app/Resources/ as before.
DiskUtility_RESOURCE_FILES = \
	DiskUtility.png \
	Dependencies.plist \
	Icons/verify.png \
	Icons/info.png \
	Icons/burn.png \
	Icons/mount.png \
	Icons/eject.png \
	Icons/journal.png \
	Icons/newimage.png \
	Icons/convert.png \
	Icons/resize.png \
	Icons/disk.png \
	Icons/volume.png \
	Icons/optical.png \
	Icons/media.png \
	Icons/image.png \
	Icons/raid.png
DiskUtility_RESOURCE_FILES_DIR = Resources
DiskUtility_LOCALIZED_RESOURCE_FILES = Localizable.strings
DiskUtility_LANGUAGES = English German Japanese

DiskUtility_MAIN_MODEL_FILE =


DiskUtility_APPLICATION_ICON = DiskUtility.png

DiskUtility_LDFLAGS = -lgnustep-base -lgnustep-gui -Wl,-rpath,/System/Library/Libraries

# Applied here (after the LDFLAGS definition above) so a plain assignment
# cannot wipe the conditional additions; guards live in the wrapper sources.
ADDITIONAL_OBJCFLAGS += $(HAVE_LIBBLKID_FLAG) $(HAVE_LIBMOUNT_FLAG) $(HAVE_LIBEXT2FS_FLAG) $(HAVE_LIBFDISK_FLAG) $(HAVE_LIBARCHIVE_FLAG) $(HAVE_DISKARBITRATION_FLAG)
DiskUtility_LDFLAGS += $(LIBS_FOR_APPROVED_LIBRARIES)

include $(GNUSTEP_MAKEFILES)/application.make

before-install::
	mkdir -p $(GNUSTEP_APPS)

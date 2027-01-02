include $(GNUSTEP_MAKEFILES)/common.make

# The tools share their sources, and so the dependency files written beside
# them: two compilers at once damage these.
.NOTPARALLEL:

# Pane tests: what the Erase and Partition panes keep when the selected
# object is merely refreshed (a rescan hands them a fresh instance with the
# same identifier) and what they reset when the user selects another object.
# They build real AppKit views, so the tool needs an X display:
#
#     cd Tests/Panes && gmake && DISPLAY=:<private Xvfb> ./obj/t_PaneChoices
#
# t_DeviceBrowser checks that the sidebar keeps a volume selected across a
# rescan, and t_WakeFlows that First Aid and Erase start an ejected disk
# before they act on it; both need the same display. Each tool switches
# itself to the plain theme (Tests/GSTestPlainTheme.h at the top of the
# repository says why), so no -GSTheme argument is needed.
#
# The panes are ARC, the test is not (the ObjectTesting macros send explicit
# retain/release), so ARC is switched on per source file below.

TEST_TOOL_NAME = t_PaneChoices t_DeviceBrowser t_WakeFlows t_ZFSPanes

SOURCES = ../../Sources

PANE_SOURCES = \
    $(SOURCES)/Controllers/DUEraseViewController.m \
    $(SOURCES)/Controllers/DUPartitionViewController.m \
    $(SOURCES)/Views/DUDiskMapView.m \
    $(SOURCES)/Views/DUDeviceCell.m \
    $(SOURCES)/Views/DUDeviceOutlineView.m \
    $(SOURCES)/Views/DUIcons.m \
    $(SOURCES)/Controllers/DUDeviceBrowserController.m \
    $(SOURCES)/Controllers/DUFirstAidViewController.m \
    $(SOURCES)/Views/DUOperationLogView.m \
    $(SOURCES)/Views/DUPaneView.m \
    $(SOURCES)/Backend/DUBackendFactory.m \
    $(SOURCES)/Backend/ZFS/DUZFSParser.m \
    $(SOURCES)/Backend/ZFS/DUZFSStorageBackend.m \
    $(SOURCES)/Backend/ZFS/DUZFSStorageBackend+Pools.m \
    $(SOURCES)/Backend/ZFS/DUZFSStorageBackend+Volumes.m \
    $(SOURCES)/Backend/ZFS/DUZFSStorageBackend+Actions.m \
    $(SOURCES)/Backend/DUMountTable.m \
    $(SOURCES)/Services/DUFiler.m \
    $(SOURCES)/Services/DUWorkspaceNotifier.m \
    $(SOURCES)/Backend/DUStorageBackend.m \
    $(SOURCES)/Backend/DUFATFormat.m \
    $(SOURCES)/Backend/DUMockStorageBackend.m \
    $(SOURCES)/Backend/ZFS/DUZFSAction.m \
    $(SOURCES)/Models/DUZFSPool.m \
    $(SOURCES)/Models/DUZFSVolume.m \
    $(SOURCES)/Operations/DUZFSOperation.m \
    $(SOURCES)/Controllers/DUPasswordPanel.m \
    $(SOURCES)/Controllers/DUInformationController.m \
    $(SOURCES)/Controllers/DUOperationController.m \
    $(SOURCES)/Controllers/DURAIDViewController.m \
    $(SOURCES)/Controllers/DUVolumesViewController.m \
    $(SOURCES)/Controllers/DUSnapshotsViewController.m \
    $(SOURCES)/Controllers/DURestoreViewController.m \
    $(SOURCES)/Views/DUPoolMapView.m \
    $(SOURCES)/Backend/Parsers/DUPartitionTypeNames.m \
    $(SOURCES)/Backend/Parsers/DUFreeBSDGEOMParser.m \
    $(SOURCES)/Backend/Parsers/DUNetBKSDisklabelParser.m \
    $(SOURCES)/Backend/Parsers/DUOpenBSDDisklabelParser.m \
    $(SOURCES)/Backend/Parsers/DUPartitionTableParser.m \
    $(SOURCES)/Models/DURAIDSet.m \
    $(SOURCES)/Models/DUDiskImage.m \
    $(SOURCES)/Models/DUOpticalMedia.m \
    $(SOURCES)/Models/DUPartition.m \
    $(SOURCES)/Models/DUPartitionLayout.m \
    $(SOURCES)/Models/DUPartitionPlan.m \
    $(SOURCES)/Models/DUStorageCapabilities.m \
    $(SOURCES)/Models/DUStorageDevice.m \
    $(SOURCES)/Models/DUStorageObject.m \
    $(SOURCES)/Models/DUStorageVolume.m \
    $(SOURCES)/Operations/DUBlankDiscOperation.m \
    $(SOURCES)/Operations/DUBurnOperation.m \
    $(SOURCES)/Operations/DUConvertImageOperation.m \
    $(SOURCES)/Operations/DUCreateImageOperation.m \
    $(SOURCES)/Operations/DUEraseOperation.m \
    $(SOURCES)/Operations/DUImageOperation.m \
    $(SOURCES)/Operations/DUOperation.m \
    $(SOURCES)/Operations/DUPartitionOperation.m \
    $(SOURCES)/Operations/DURAIDOperation.m \
    $(SOURCES)/Operations/DURepairOperation.m \
    $(SOURCES)/Operations/DUResizeImageOperation.m \
    $(SOURCES)/Operations/DURestoreOperation.m \
    $(SOURCES)/Operations/DUVerifyDiscOperation.m \
    $(SOURCES)/Operations/DUVerifyOperation.m \
    $(SOURCES)/Services/DUAuthorizationManager.m \
    $(SOURCES)/Services/DUDeviceEventSource.m \
    $(SOURCES)/Services/DUDeviceMonitor.m \
    $(SOURCES)/Services/DUImageService.m \
    $(SOURCES)/Services/DUNotifications.m \
    $(SOURCES)/Services/DUOperationManager.m \
    $(SOURCES)/Services/DUStorageManager.m \
    $(SOURCES)/Utilities/DUErrors.m \
    $(SOURCES)/Utilities/DUParsing.m \
    $(SOURCES)/Utilities/DUProcessRunner.m \
    $(SOURCES)/Utilities/DURepairPermissionsTool.m \
    $(SOURCES)/Utilities/DUSHA256.m

t_PaneChoices_OBJC_FILES = ../TestPaneChoices.m $(PANE_SOURCES)
t_ZFSPanes_OBJC_FILES = ../TestZFSPanes.m $(PANE_SOURCES)
t_DeviceBrowser_OBJC_FILES = ../TestDeviceBrowser.m $(PANE_SOURCES)
t_WakeFlows_OBJC_FILES = ../TestWakeFlows.m ../TestControllableBackend.m \
    $(PANE_SOURCES)
../TestControllableBackend.m_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions

# gnustep-make keys per-file flags by the path exactly as listed above.
$(foreach f,$(PANE_SOURCES),$(eval $(f)_FILE_FLAGS += -fobjc-arc -fobjc-arc-exceptions))

t_PaneChoices_OBJCFLAGS = -fobjc-runtime=gnustep-2.0 -fblocks -Wall -Wextra
t_DeviceBrowser_OBJCFLAGS = $(t_PaneChoices_OBJCFLAGS)
t_WakeFlows_OBJCFLAGS = $(t_PaneChoices_OBJCFLAGS)
t_ZFSPanes_OBJCFLAGS = $(t_PaneChoices_OBJCFLAGS)

t_PaneChoices_TOOL_LIBS = -lgnustep-gui -lgnustep-base
t_DeviceBrowser_TOOL_LIBS = $(t_PaneChoices_TOOL_LIBS)
t_WakeFlows_TOOL_LIBS = $(t_PaneChoices_TOOL_LIBS)
t_ZFSPanes_TOOL_LIBS = $(t_PaneChoices_TOOL_LIBS)

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework

ADDITIONAL_INCLUDE_DIRS += \
    -I../.. \
    -I$(SOURCES) \
    -I$(SOURCES)/Controllers \
    -I$(SOURCES)/Views \
    -I$(SOURCES)/Models \
    -I$(SOURCES)/Services \
    -I$(SOURCES)/Operations \
    -I$(SOURCES)/Utilities \
    -I$(SOURCES)/Backend \
    -I$(SOURCES)/Backend/Parsers \
    -I$(SOURCES)/Backend/ZFS \
    -I..

# GUI tools start in the plain theme (GSTestPlainTheme.h says why)
ADDITIONAL_INCLUDE_DIRS += -I../../../Tests

include $(GNUSTEP_MAKEFILES)/test-tool.make

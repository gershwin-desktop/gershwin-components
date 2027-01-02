/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUVolumesViewController.h"

#import "AppearanceMetrics.h"
#import "DUErrors.h"
#import "DUOperationLogView.h"
#import "DUPaneView.h"
#import "DUParsing.h"
#import "DUPasswordPanel.h"
#import "DUPoolMapView.h"
#import "DUStorageCapabilities.h"
#import "DUStorageManager.h"
#import "DUStorageObject.h"
#import "DUZFSAction.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"

static const CGFloat kMapHeight = 40.0;

@interface DUVolumesViewController ()
    <DUPoolMapViewDelegate, NSTableViewDataSource, NSTableViewDelegate>

@property (nonatomic, strong) DUStorageManager *storageManager;
@property (nonatomic, strong) DUZFSRunner *runner;
@property (nonatomic, strong, readwrite) NSView *view;

@property (nonatomic, strong) NSTextField *noteField;
@property (nonatomic, strong) DUPoolMapView *mapView;
@property (nonatomic, strong) NSScrollView *scrollView;
@property (nonatomic, strong) NSTableView *table;
@property (nonatomic, strong) NSButton *addButton;
@property (nonatomic, strong) NSButton *removeButton;
@property (nonatomic, strong) NSButton *optionsButton;
@property (nonatomic, strong) NSButton *lockButton;

@property (nonatomic, strong) DUZFSPool *pool;
@property (nonatomic, copy) NSArray<DUZFSVolume *> *volumes;
@property (nonatomic, copy) NSString *shownIdentifier;
@property (nonatomic, copy) NSString *selectedIdentifier;
@property (nonatomic) BOOL externallyDisabled;
@end

@implementation DUVolumesViewController

- (NSArray<NSArray *> *)columns
{
    return @[
        @[ @"name", NSLocalizedString(@"Name", nil), @22 ],
        @[ @"used", NSLocalizedString(@"Used", nil), @18 ],
        @[ @"quota", NSLocalizedString(@"Quota", nil), @18 ],
        @[ @"reserve", NSLocalizedString(@"Reserve", nil), @18 ],
        @[ @"mount", NSLocalizedString(@"Mount Point", nil), @24 ],
    ];
}

- (instancetype)initWithStorageManager:(DUStorageManager *)manager
                               logView:(DUOperationLogView *)logView
{
    NSParameterAssert(manager != nil);
    NSParameterAssert(logView != nil);
    if ((self = [super init]) == nil) {
        return nil;
    }
    _storageManager = manager;
    _runner = [[DUZFSRunner alloc] initWithStorageManager:manager
                                                  logView:logView];
    __weak DUVolumesViewController *weakSelf = self;
    _runner.stateChanged = ^{
        [weakSelf updateButtons];
    };

    DUPaneView *pane =
        [[DUPaneView alloc] initWithFrame:NSMakeRect(0, 0, 440, 250)];
    pane.layoutOwner = self;
    pane.layoutSelector = @selector(relayout);
    pane.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _view = pane;

    _noteField = DUZFSNote(@"");
    _mapView = [[DUPoolMapView alloc] initWithFrame:NSMakeRect(0, 0, 100, 40)];
    _mapView.delegate = self;
    NSScrollView *scroll = nil;
    _table = DUZFSTable([self columns], self, &scroll);
    _scrollView = scroll;
    _table.allowsMultipleSelection = NO;
    _addButton = DUZFSSmallButton(@"+", self, @selector(addClicked:));
    _removeButton = DUZFSSmallButton(@"-", self, @selector(removeClicked:));
    _optionsButton = DUZFSButton(NSLocalizedString(@"Options...", nil), self,
                                 @selector(optionsClicked:));
    _lockButton = DUZFSButton(NSLocalizedString(@"Unlock...", nil), self,
                              @selector(lockClicked:));
    for (NSView *subview in @[ _noteField, _mapView, _scrollView, _addButton,
                               _removeButton, _optionsButton, _lockButton ]) {
        [_view addSubview:subview];
    }
    [self updateButtons];
    [self relayout];
    return self;
}

- (instancetype)init
{
    // Declared unavailable; the asserts of the designated one reject it.
    return [self initWithStorageManager:nil logView:nil];
}

- (void)relayout
{
    CGFloat width = NSWidth(_view.frame);
    CGFloat height = NSHeight(_view.frame);
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat inner = MAX(width - 2 * side, 1);
    CGFloat noteHeight = DUZFSTextHeight(_noteField, inner);
    CGFloat top = height - METRICS_CONTENT_TOP_MARGIN - noteHeight;
    _noteField.frame = NSMakeRect(side, top, inner, noteHeight);
    top -= METRICS_SPACE_8 + kMapHeight;
    _mapView.frame = NSMakeRect(side, top, inner, kMapHeight);

    CGFloat buttons = DUZFSLayoutButtons(
        @[ _addButton, _removeButton, _optionsButton ], _lockButton, width);
    CGFloat bottom = buttons + METRICS_SPACE_8;
    _scrollView.frame = NSMakeRect(side, bottom, inner,
                                   MAX(top - METRICS_SPACE_8 - bottom, 0));
    DUZFSFitColumns(_table, [self columns]);
}

#pragma mark - State

- (void)refreshForObject:(DUStorageObject *)object
            capabilities:(DUStorageCapabilities *)capabilities
{
    // A fresh instance of the same object is a refresh: the chosen volume
    // stays. Another object in the sidebar chooses the volume anew.
    if (![object.identifier isEqualToString:_shownIdentifier]) {
        _selectedIdentifier = [object isKindOfClass:[DUZFSVolume class]]
            ? [object.identifier copy] : nil;
    }
    _shownIdentifier = [object.identifier copy];
    _pool = [DUZFSPool poolOfObject:object];
    _volumes = DUZFSVolumesOfObject(_pool);
    if ([self selectedVolume] == nil) {
        _selectedIdentifier = nil;
    }

    if (_pool == nil) {
        _noteField.stringValue = NSLocalizedString(
            @"Select a pool to see the volumes in it.", nil);
    } else if (!_pool.imported) {
        _noteField.stringValue = NSLocalizedString(
            @"This pool is ejected. Mount it to see its volumes.", nil);
    } else {
        _noteField.stringValue = [NSString stringWithFormat:NSLocalizedString(
            @"The volumes in \"%@\" share its free space, %@ of %@.", nil),
            _pool.displayName, DUZFSSize(_pool.availableBytes),
            DUZFSSize(_pool.capacityBytes)];
    }
    _mapView.pool = _pool;
    _mapView.selectedIdentifier = _selectedIdentifier;
    [_table reloadData];
    [self selectTableRow];
    [self updateButtons];
    [self relayout];
}

- (void)setControlsEnabled:(BOOL)enabled
{
    _externallyDisabled = !enabled;
    [self updateButtons];
}

- (DUZFSVolume *)selectedVolume
{
    return [self volumeWithIdentifier:_selectedIdentifier];
}

- (DUZFSVolume *)volumeWithIdentifier:(NSString *)identifier
{
    for (DUZFSVolume *volume in _volumes) {
        if ([volume.identifier isEqualToString:identifier]) {
            return volume;
        }
    }
    return nil;
}

// The volume whose password unlocks the given one.
- (DUZFSVolume *)encryptionRootOfVolume:(DUZFSVolume *)volume
{
    for (DUZFSVolume *other in _volumes) {
        if ([other.datasetName isEqualToString:volume.encryptionRoot]) {
            return other;
        }
    }
    return volume;
}

- (void)selectTableRow
{
    DUZFSVolume *selected = [self selectedVolume];
    if (selected == nil) {
        [_table deselectAll:nil];
        return;
    }
    NSInteger row = (NSInteger)[_volumes indexOfObjectIdenticalTo:selected];
    [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row]
        byExtendingSelection:NO];
    [_table scrollRowToVisible:row];
}

- (void)updateButtons
{
    DUZFSVolume *volume = [self selectedVolume];
    BOOL busy = _runner.isRunning || _externallyDisabled;
    BOOL writable = _pool != nil && _pool.imported && !_pool.readOnly;
    BOOL editable = writable && volume != nil && !volume.systemVolume && !busy;
    NSString *why = nil;
    if (volume.systemVolume) {
        why = NSLocalizedString(
            @"The running system needs this volume.", nil);
    } else if (_pool.readOnly) {
        why = NSLocalizedString(@"This pool can only be read.", nil);
    }

    _addButton.enabled = writable && !busy;
    _addButton.toolTip = _pool.readOnly ? why
        : NSLocalizedString(@"Add a volume", nil);
    _removeButton.enabled = editable;
    _removeButton.toolTip = why ?: NSLocalizedString(@"Delete the volume", nil);
    _optionsButton.enabled = editable && !volume.virtualDisk;
    _optionsButton.toolTip = why ?: (volume.virtualDisk
        ? NSLocalizedString(@"A virtual disk has no options.", nil) : nil);

    BOOL lockable = volume.encrypted && volume.usesPassword;
    _lockButton.hidden = !lockable;
    if (lockable) {
        DUZFSVolume *root = [self encryptionRootOfVolume:volume];
        DUZFSSetButtonTitle(_lockButton, volume.locked
            ? NSLocalizedString(@"Unlock...", nil)
            : NSLocalizedString(@"Lock", nil));
        BOOL needed = !volume.locked && (root.systemVolume || volume.systemVolume);
        _lockButton.enabled = writable && !busy && !needed;
        _lockButton.toolTip = root == volume ? (needed ? why : nil)
            : [NSString stringWithFormat:NSLocalizedString(
                  @"Applies to \"%@\" and the volumes in it.", nil),
                  root.displayName];
    }
    [self relayoutButtons];
}

// The lock button's title and visibility change the rows of buttons.
- (void)relayoutButtons
{
    if (_scrollView == nil) {
        return;
    }
    CGFloat width = NSWidth(_view.frame);
    CGFloat buttons = DUZFSLayoutButtons(
        @[ _addButton, _removeButton, _optionsButton ], _lockButton, width);
    NSRect frame = _scrollView.frame;
    CGFloat top = NSMaxY(frame);
    frame.origin.y = buttons + METRICS_SPACE_8;
    frame.size.height = MAX(top - frame.origin.y, 0);
    _scrollView.frame = frame;
    [_view setNeedsDisplay:YES];
}

#pragma mark - Selection

- (void)selectVolumeWithIdentifier:(NSString *)identifier
{
    _selectedIdentifier = [identifier copy];
    _mapView.selectedIdentifier = identifier;
    [self updateButtons];
}

- (void)poolMapView:(DUPoolMapView *)sender
    didSelectVolumeWithIdentifier:(NSString *)identifier
{
    [self selectVolumeWithIdentifier:identifier];
    [self selectTableRow];
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    NSInteger row = _table.selectedRow;
    if (row >= 0 && row < (NSInteger)_volumes.count) {
        [self selectVolumeWithIdentifier:_volumes[(NSUInteger)row].identifier];
    }
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    return (NSInteger)_volumes.count;
}

- (id)tableView:(NSTableView *)tableView
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
    DUZFSVolume *volume = _volumes[(NSUInteger)row];
    NSString *key = (NSString *)column.identifier;
    if ([key isEqualToString:@"name"]) {
        NSString *indent = [@"" stringByPaddingToLength:
            4 * DUZFSDepthOfVolume(volume) withString:@" " startingAtIndex:0];
        return [indent stringByAppendingString:volume.displayName ?: @""];
    }
    if ([key isEqualToString:@"used"]) {
        return DUZFSSize(volume.usedBytes);
    }
    if ([key isEqualToString:@"quota"]) {
        return volume.quotaBytes > 0 ? DUZFSSize(volume.quotaBytes)
                                     : NSLocalizedString(@"None", nil);
    }
    if ([key isEqualToString:@"reserve"]) {
        return volume.reserveBytes > 0 ? DUZFSSize(volume.reserveBytes)
                                       : NSLocalizedString(@"None", nil);
    }
    if (volume.locked) {
        return NSLocalizedString(@"Locked", nil);
    }
    if (volume.virtualDisk) {
        return NSLocalizedString(@"Virtual Disk", nil);
    }
    return volume.mountPoint ?: NSLocalizedString(@"Not mounted", nil);
}

#pragma mark - Adding and changing

- (NSArray<NSString *> *)siblingNamesIn:(DUStorageObject *)parent
                                 except:(DUZFSVolume *)volume
{
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (DUStorageObject *child in parent.children) {
        if (child != volume) {
            [names addObject:child.displayName ?: @""];
        }
    }
    return names;
}

// What is wrong with the entries of a volume panel, nil when nothing.
- (NSString *)problemWithName:(NSString *)name
                   takenNames:(NSArray<NSString *> *)taken
                   quotaField:(NSTextField *)quotaField
                   quotaUnits:(NSPopUpButton *)quotaUnits
                 reserveField:(NSTextField *)reserveField
                 reserveUnits:(NSPopUpButton *)reserveUnits
                   ownReserve:(unsigned long long)ownReserve
{
    NSString *problem = [DUZFSAction problemWithName:name forPool:NO];
    if (problem != nil) {
        return problem;
    }
    if ([taken containsObject:name]) {
        return NSLocalizedString(@"A volume of this name already exists.", nil);
    }
    unsigned long long quota = 0;
    unsigned long long reserve = 0;
    if (!DUZFSBytesFromField(quotaField, quotaUnits, &quota) ||
        !DUZFSBytesFromField(reserveField, reserveUnits, &reserve)) {
        return NSLocalizedString(@"Enter the size as a number.", nil);
    }
    if (quota > 0 && reserve > quota) {
        return NSLocalizedString(
            @"The reserve cannot be larger than the quota.", nil);
    }
    if (reserve > ownReserve && reserve - ownReserve > _pool.availableBytes) {
        return [NSString stringWithFormat:NSLocalizedString(
            @"The reserve cannot be larger than the free space, %@.", nil),
            DUZFSSize(_pool.availableBytes)];
    }
    return nil;
}

- (void)addClicked:(id)sender
{
    if (_pool == nil) {
        return;
    }
    DUFormPanel *panel = [[DUFormPanel alloc]
        initWithTitle:NSLocalizedString(@"New Volume", nil)];
    NSTextField *name = [panel addFieldWithLabel:NSLocalizedString(@"Name:", nil)
                                           value:@""];
    NSPopUpButton *format =
        [panel addPopUpWithLabel:NSLocalizedString(@"Format:", nil)];
    [format addItemWithTitle:@"ZFS"];
    [format addItemWithTitle:NSLocalizedString(@"ZFS (Encrypted)", nil)];
    NSPopUpButton *inside = nil;
    NSMutableArray<DUStorageObject *> *parents =
        [NSMutableArray arrayWithObject:_pool];
    if (_volumes.count > 0) {
        inside = [panel addPopUpWithLabel:NSLocalizedString(@"Inside:", nil)];
        DUZFSAddChoice(inside, _pool.displayName);
        for (DUZFSVolume *volume in _volumes) {
            if (volume.virtualDisk || volume.locked) {
                continue;
            }
            [parents addObject:volume];
            DUZFSAddChoice(inside, volume.datasetName);
        }
        // Items added to the menu leave the popup without a selection.
        [inside selectItemAtIndex:0];
    }
    [panel addNote:NSLocalizedString(@"Size Options", nil)];
    NSPopUpButton *quotaUnits = nil;
    NSTextField *quota = [panel addSizeFieldWithLabel:
        NSLocalizedString(@"Quota:", nil) bytes:0 units:&quotaUnits];
    NSPopUpButton *reserveUnits = nil;
    NSTextField *reserve = [panel addSizeFieldWithLabel:
        NSLocalizedString(@"Reserve:", nil) bytes:0 units:&reserveUnits];
    NSButton *compress = [panel addCheckbox:
        NSLocalizedString(@"Compress files", nil) checked:YES];
    DUStorageObject *(^parent)(void) = ^DUStorageObject * {
        return parents[(NSUInteger)MAX(inside.indexOfSelectedItem, 0)];
    };
    __weak DUVolumesViewController *weakSelf = self;
    panel.validate = ^NSString * {
        return [weakSelf problemWithName:name.stringValue
            takenNames:[weakSelf siblingNamesIn:parent() except:nil]
            quotaField:quota quotaUnits:quotaUnits
            reserveField:reserve reserveUnits:reserveUnits ownReserve:0];
    };
    if ([panel runWithButton:NSLocalizedString(@"Add", nil)] != DUFormPanelOK) {
        return;
    }
    NSString *password = nil;
    if (format.indexOfSelectedItem == 1) {
        password = [DUPasswordPanel newPasswordForVolumeNamed:name.stringValue];
        if (password == nil) {
            return;
        }
    }
    unsigned long long quotaBytes = 0;
    unsigned long long reserveBytes = 0;
    DUZFSBytesFromField(quota, quotaUnits, &quotaBytes);
    DUZFSBytesFromField(reserve, reserveUnits, &reserveBytes);
    [_runner run:[DUZFSAction addVolumeNamed:name.stringValue
                                          to:parent()
                                       quota:quotaBytes
                                     reserve:reserveBytes
                                  compressed:compress.state == NSOnState
                                    password:password]];
}

- (void)optionsClicked:(id)sender
{
    DUZFSVolume *volume = [self selectedVolume];
    if (volume == nil) {
        return;
    }
    DUFormPanel *panel = [[DUFormPanel alloc] initWithTitle:
        [NSString stringWithFormat:NSLocalizedString(@"Options for \"%@\"", nil),
                  volume.displayName]];
    NSTextField *name = [panel addFieldWithLabel:NSLocalizedString(@"Name:", nil)
                                           value:volume.displayName];
    [panel addNote:NSLocalizedString(@"Size Options", nil)];
    NSPopUpButton *quotaUnits = nil;
    NSTextField *quota = [panel addSizeFieldWithLabel:
        NSLocalizedString(@"Quota:", nil) bytes:volume.quotaBytes
        units:&quotaUnits];
    NSPopUpButton *reserveUnits = nil;
    NSTextField *reserve = [panel addSizeFieldWithLabel:
        NSLocalizedString(@"Reserve:", nil) bytes:volume.reserveBytes
        units:&reserveUnits];
    NSButton *compress = [panel addCheckbox:
        NSLocalizedString(@"Compress files", nil) checked:volume.compressed];
    if (volume.usesPassword && !volume.locked &&
        [volume.datasetName isEqualToString:volume.encryptionRoot]) {
        [panel addExtraButton:NSLocalizedString(@"Change Password...", nil)];
    }
    // Rounded text must not change a size the user did not touch.
    NSString *quotaText = [quota.stringValue copy];
    NSInteger quotaUnit = quotaUnits.indexOfSelectedItem;
    NSString *reserveText = [reserve.stringValue copy];
    NSInteger reserveUnit = reserveUnits.indexOfSelectedItem;
    __weak DUVolumesViewController *weakSelf = self;
    panel.validate = ^NSString * {
        return [weakSelf problemWithName:name.stringValue
            takenNames:[weakSelf siblingNamesIn:volume.parent except:volume]
            quotaField:quota quotaUnits:quotaUnits
            reserveField:reserve reserveUnits:reserveUnits
            ownReserve:volume.reserveBytes];
    };
    DUFormPanelResult result =
        [panel runWithButton:NSLocalizedString(@"Apply", nil)];
    if (result == DUFormPanelExtra) {
        NSString *password =
            [DUPasswordPanel newPasswordForVolumeNamed:volume.displayName];
        if (password != nil) {
            [_runner run:[DUZFSAction changePasswordOfVolume:volume
                                                          to:password]];
        }
        return;
    }
    if (result != DUFormPanelOK) {
        return;
    }
    unsigned long long quotaBytes = volume.quotaBytes;
    unsigned long long reserveBytes = volume.reserveBytes;
    if (![quota.stringValue isEqualToString:quotaText] ||
        quotaUnits.indexOfSelectedItem != quotaUnit) {
        DUZFSBytesFromField(quota, quotaUnits, &quotaBytes);
    }
    if (![reserve.stringValue isEqualToString:reserveText] ||
        reserveUnits.indexOfSelectedItem != reserveUnit) {
        DUZFSBytesFromField(reserve, reserveUnits, &reserveBytes);
    }
    [_runner run:[DUZFSAction changeVolume:volume
                                      name:name.stringValue
                                     quota:quotaBytes
                                   reserve:reserveBytes
                                compressed:compress.state == NSOnState]];
}

- (NSString *)deletionWarningForVolume:(DUZFSVolume *)volume
{
    NSUInteger nested = DUZFSVolumesOfObject(volume).count;
    NSString *what = nested == 0
        ? [NSString stringWithFormat:NSLocalizedString(
              @"The volume \"%@\", its files and its snapshots are deleted.",
              nil), volume.displayName]
        : [NSString stringWithFormat:NSLocalizedString(
              @"The volume \"%@\", the volumes in it (%lu), their files and "
              @"snapshots are deleted.", nil), volume.displayName,
              (unsigned long)nested];
    return [what stringByAppendingFormat:@" %@",
        NSLocalizedString(@"This cannot be undone.", nil)];
}

- (void)removeClicked:(id)sender
{
    DUZFSVolume *volume = [self selectedVolume];
    if (volume == nil ||
        !DUZFSConfirm(NSLocalizedString(@"Delete Volume", nil),
                      [self deletionWarningForVolume:volume],
                      NSLocalizedString(@"Delete", nil))) {
        return;
    }
    [_runner run:[DUZFSAction deleteVolume:volume]];
}

#pragma mark - Locking

- (void)lockClicked:(id)sender
{
    DUZFSVolume *volume = [self selectedVolume];
    if (volume == nil) {
        return;
    }
    DUZFSVolume *root = [self encryptionRootOfVolume:volume];
    if (!volume.locked) {
        [_runner run:[DUZFSAction lockVolume:root]];
        return;
    }
    [self unlockVolume:root failed:NO];
}

- (void)unlockVolume:(DUZFSVolume *)volume failed:(BOOL)failed
{
    NSString *password =
        [DUPasswordPanel passwordForVolumeNamed:volume.displayName failed:failed];
    if (password == nil) {
        return;
    }
    __weak DUVolumesViewController *weakSelf = self;
    [_runner run:[DUZFSAction unlockVolume:volume password:password]
         handled:^BOOL(NSError *error) {
             // Asking again is how a wrong password is reported.
             if (error.code != DUErrorPermissionDenied) {
                 return NO;
             }
             [weakSelf unlockVolume:volume failed:YES];
             return YES;
         }
      completion:nil];
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DURAIDViewController.h"

#import "AppearanceMetrics.h"
#import "DUOperationLogView.h"
#import "DUPaneView.h"
#import "DUParsing.h"
#import "DUPartition.h"
#import "DUPasswordPanel.h"
#import "DUPoolMapView.h"
#import "DUStorageCapabilities.h"
#import "DUStorageDevice.h"
#import "DUStorageManager.h"
#import "DUStorageObject.h"
#import "DUZFSAction.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"

static const CGFloat kMaximumControlWidth = 300.0;
static const CGFloat kCheckColumnWidth = 24.0;

static unsigned long long SizeOfDevice(DUStorageObject *object)
{
    if ([object isKindOfClass:[DUStorageDevice class]]) {
        return ((DUStorageDevice *)object).capacityBytes;
    }
    return [object isKindOfClass:[DUPartition class]]
        ? ((DUPartition *)object).sizeBytes : 0;
}

// A disk of a pool belongs to the spare, cache or log disks, not the data.
static BOOL IsAuxiliaryGroup(DUZFSDisk *disk)
{
    return [@[ @"spares", @"cache", @"logs" ] containsObject:disk.kind ?: @""];
}

static BOOL IsLeafOnline(DUZFSDisk *disk)
{
    return disk.health == DUZFSHealthOnline;
}

// Whether the data survives when this disk stops working too.
static BOOL DataSurvivesWithout(DUZFSDisk *disk)
{
    DUZFSDisk *group = disk.parent;
    if (group == nil || IsAuxiliaryGroup(group)) {
        return group != nil;
    }
    NSInteger working = 0;
    for (DUZFSDisk *sibling in group.children) {
        working += sibling != disk && IsLeafOnline(sibling) ? 1 : 0;
    }
    if ([group.kind isEqualToString:kDUZFSLayoutMirror]) {
        return working > 0;
    }
    NSInteger parity = [group.kind hasPrefix:@"raidz"]
        ? [group.kind substringFromIndex:5].integerValue : 0;
    return (NSInteger)group.children.count - working - 1 < parity;
}

@interface DURAIDViewController ()
    <NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate>

@property (nonatomic, strong) DUStorageManager *storageManager;
@property (nonatomic, strong) DUOperationLogView *logView;
@property (nonatomic, strong) DUZFSRunner *runner;
@property (nonatomic, strong, readwrite) NSView *view;
@property (nonatomic, strong) NSTextField *noteField;

// Making a pool.
@property (nonatomic, strong) NSTextField *nameLabel;
@property (nonatomic, strong) NSTextField *nameField;
@property (nonatomic, strong) NSTextField *formatLabel;
@property (nonatomic, strong) NSPopUpButton *formatPopup;
@property (nonatomic, strong) NSTextField *typeLabel;
@property (nonatomic, strong) NSPopUpButton *typePopup;
@property (nonatomic, strong) NSScrollView *deviceScroll;
@property (nonatomic, strong) NSTableView *deviceTable;
@property (nonatomic, strong) NSTextField *summaryField;
@property (nonatomic, strong) NSButton *createButton;
@property (nonatomic, copy) NSArray<DUStorageObject *> *devices;
@property (nonatomic, strong) NSMutableSet<NSString *> *ticked;

// Looking after a pool.
@property (nonatomic, strong) NSScrollView *diskScroll;
@property (nonatomic, strong) NSTableView *diskTable;
@property (nonatomic, strong) NSTextField *scanField;
@property (nonatomic, strong) NSButton *addButton;
@property (nonatomic, strong) NSButton *removeButton;
@property (nonatomic, strong) NSButton *rebuildButton;
@property (nonatomic, strong) NSButton *turnButton;
@property (nonatomic, strong) NSButton *deleteButton;
@property (nonatomic, strong) DUZFSPool *pool;
@property (nonatomic, copy) NSArray<DUZFSDisk *> *rows;
@property (nonatomic, copy) NSString *selectedToken;

@property (nonatomic, copy) NSString *shownIdentifier;
@property (nonatomic) BOOL externallyDisabled;
@end

@implementation DURAIDViewController

- (NSArray<NSArray *> *)deviceColumns
{
    return @[
        @[ @"name", NSLocalizedString(@"Name", nil), @70 ],
        @[ @"size", NSLocalizedString(@"Size", nil), @30 ],
    ];
}

- (NSArray<NSArray *> *)diskColumns
{
    return @[
        @[ @"name", NSLocalizedString(@"Name", nil), @46 ],
        @[ @"size", NSLocalizedString(@"Size", nil), @18 ],
        @[ @"status", NSLocalizedString(@"Status", nil), @36 ],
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
    _logView = logView;
    _ticked = [NSMutableSet set];
    _runner = [[DUZFSRunner alloc] initWithStorageManager:manager
                                                  logView:logView];
    __weak DURAIDViewController *weakSelf = self;
    _runner.stateChanged = ^{
        [weakSelf updateControls];
    };

    DUPaneView *pane =
        [[DUPaneView alloc] initWithFrame:NSMakeRect(0, 0, 440, 250)];
    pane.layoutOwner = self;
    pane.layoutSelector = @selector(relayout);
    pane.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _view = pane;

    _noteField = DUZFSNote(@"");
    _nameLabel = DUZFSLabel(NSLocalizedString(@"RAID Set Name:", nil));
    _nameField = [[NSTextField alloc] initWithFrame:
        NSMakeRect(0, 0, 100, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    _nameField.delegate = self;
    _formatLabel = DUZFSLabel(NSLocalizedString(@"Volume Format:", nil));
    _formatPopup = [self popUp];
    [_formatPopup addItemWithTitle:@"ZFS"];
    [_formatPopup addItemWithTitle:NSLocalizedString(@"ZFS (Encrypted)", nil)];
    _typeLabel = DUZFSLabel(NSLocalizedString(@"RAID Type:", nil));
    _typePopup = [self popUp];
    for (NSArray *type in @[
             @[ NSLocalizedString(@"Mirrored RAID Set", nil), kDUZFSLayoutMirror ],
             @[ NSLocalizedString(@"Striped RAID Set", nil), kDUZFSLayoutStripe ],
             @[ NSLocalizedString(@"Striped with Parity - 1 disk may fail", nil),
                kDUZFSLayoutParity1 ],
             @[ NSLocalizedString(@"Striped with Parity - 2 disks may fail", nil),
                kDUZFSLayoutParity2 ],
             @[ NSLocalizedString(@"Striped with Parity - 3 disks may fail", nil),
                kDUZFSLayoutParity3 ],
         ]) {
        [_typePopup addItemWithTitle:type[0]];
        _typePopup.lastItem.representedObject = type[1];
    }
    _typePopup.target = self;
    _typePopup.action = @selector(typeChanged:);

    NSScrollView *scroll = nil;
    _deviceTable = DUZFSTable([self deviceColumns], self, &scroll);
    _deviceScroll = scroll;
    NSTableColumn *check = [[NSTableColumn alloc] initWithIdentifier:@"use"];
    NSButtonCell *box = [[NSButtonCell alloc] init];
    box.buttonType = NSSwitchButton;
    box.title = @"";
    box.imagePosition = NSImageOnly;
    check.dataCell = box;
    [check.headerCell setStringValue:@""];
    check.width = kCheckColumnWidth;
    [_deviceTable addTableColumn:check];
    [_deviceTable moveColumn:_deviceTable.numberOfColumns - 1 toColumn:0];
    _summaryField = DUZFSNote(@"");
    _createButton = DUZFSButton(NSLocalizedString(@"Create", nil), self,
                                @selector(createClicked:));

    _diskTable = DUZFSTable([self diskColumns], self, &scroll);
    _diskScroll = scroll;
    _scanField = DUZFSNote(@"");
    _addButton = DUZFSButton(NSLocalizedString(@"Add...", nil), self,
                             @selector(addClicked:));
    _removeButton = DUZFSButton(NSLocalizedString(@"Remove", nil), self,
                                @selector(removeClicked:));
    _rebuildButton = DUZFSButton(NSLocalizedString(@"Rebuild...", nil), self,
                                 @selector(rebuildClicked:));
    _turnButton = DUZFSButton(NSLocalizedString(@"Turn Off", nil), self,
                              @selector(turnClicked:));
    _deleteButton = DUZFSButton(NSLocalizedString(@"Delete...", nil), self,
                                @selector(deleteClicked:));

    for (NSView *subview in @[ _noteField, _nameLabel, _nameField, _formatLabel,
                               _formatPopup, _typeLabel, _typePopup,
                               _deviceScroll, _summaryField, _createButton,
                               _diskScroll, _scanField, _addButton,
                               _removeButton, _rebuildButton, _turnButton,
                               _deleteButton ]) {
        [_view addSubview:subview];
    }
    [self refreshForObject:nil capabilities:nil];
    return self;
}

- (instancetype)init
{
    // Declared unavailable; the asserts of the designated one reject it.
    return [self initWithStorageManager:nil logView:nil];
}

- (NSPopUpButton *)popUp
{
    NSPopUpButton *popup = [[NSPopUpButton alloc]
        initWithFrame:NSMakeRect(0, 0, 100, METRICS_BUTTON_HEIGHT)];
    popup.font = METRICS_FONT_SYSTEM_REGULAR_13;
    return popup;
}

#pragma mark - Layout

- (BOOL)isMakingPool
{
    return !_deviceScroll.isHidden;
}

- (void)relayout
{
    CGFloat width = NSWidth(_view.frame);
    CGFloat height = NSHeight(_view.frame);
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat inner = MAX(width - 2 * side, 1);
    CGFloat top = height - METRICS_CONTENT_TOP_MARGIN;
    if (!_noteField.isHidden) {
        CGFloat noteHeight = DUZFSTextHeight(_noteField, inner);
        top -= noteHeight;
        _noteField.frame = NSMakeRect(side, top, inner, noteHeight);
        top -= METRICS_SPACE_8;
    }
    if ([self isMakingPool]) {
        [self layoutNewPoolFrom:top width:width];
    } else if (!_diskScroll.isHidden) {
        [self layoutPoolFrom:top width:width];
    }
}

- (void)layoutNewPoolFrom:(CGFloat)top width:(CGFloat)width
{
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat inner = MAX(width - 2 * side, 1);
    CGFloat column = side + DUWidestLabelWidth(
        @[ _nameLabel, _formatLabel, _typeLabel ]) + METRICS_SPACE_8;
    CGFloat controlWidth =
        MAX(MIN(width - side - column, kMaximumControlWidth), 1);
    for (NSArray *row in @[ @[ _nameLabel, _nameField ],
                            @[ _formatLabel, _formatPopup ],
                            @[ _typeLabel, _typePopup ] ]) {
        NSView *control = row[1];
        top -= NSHeight(control.frame);
        control.frame = NSMakeRect(column, top, controlWidth,
                                   NSHeight(control.frame));
        DUPlaceLabelBeforeControl(row[0], control);
        top -= METRICS_SPACE_8;
    }
    // The sentence about the choice shares the row of the button.
    [_createButton setFrameOrigin:NSMakePoint(
        width - side - NSWidth(_createButton.frame),
        METRICS_CONTENT_BOTTOM_MARGIN)];
    CGFloat summaryWidth = MAX(inner - NSWidth(_createButton.frame) -
                               METRICS_BUTTON_HORIZ_INTERSPACE, 1);
    CGFloat summaryHeight = DUZFSTextHeight(_summaryField, summaryWidth);
    _summaryField.frame = NSMakeRect(side, METRICS_CONTENT_BOTTOM_MARGIN,
                                     summaryWidth, summaryHeight);
    CGFloat bottom = METRICS_CONTENT_BOTTOM_MARGIN +
        MAX(summaryHeight, METRICS_BUTTON_HEIGHT) + METRICS_SPACE_8;
    _deviceScroll.frame = NSMakeRect(side, bottom, inner, MAX(top - bottom, 0));
    CGFloat available = NSWidth(_deviceScroll.contentView.frame) -
        kCheckColumnWidth - 3 * _deviceTable.intercellSpacing.width;
    [_deviceTable tableColumnWithIdentifier:@"name"].width =
        floor(available * 0.7);
    [_deviceTable tableColumnWithIdentifier:@"size"].width =
        floor(available * 0.3);
    [_deviceTable sizeLastColumnToFit];
}

- (void)layoutPoolFrom:(CGFloat)top width:(CGFloat)width
{
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat inner = MAX(width - 2 * side, 1);
    CGFloat bottom = DUZFSLayoutButtons(
        @[ _addButton, _removeButton, _rebuildButton, _turnButton ],
        _deleteButton, width) + METRICS_SPACE_8;
    CGFloat scanHeight = DUZFSTextHeight(_scanField, inner);
    _scanField.frame = NSMakeRect(side, bottom, inner, scanHeight);
    if (scanHeight > 0) {
        bottom += scanHeight + METRICS_SPACE_8;
    }
    _diskScroll.frame = NSMakeRect(side, bottom, inner, MAX(top - bottom, 0));
    DUZFSFitColumns(_diskTable, [self diskColumns]);
}

#pragma mark - State

- (void)refreshForObject:(DUStorageObject *)object
            capabilities:(DUStorageCapabilities *)capabilities
{
    if ([object isKindOfClass:[DUStorageVolume class]] &&
        object.parent.type == DUStorageObjectTypePartition) {
        // The list of devices shows the volume for both of them.
        object = object.parent;
    }
    BOOL same = object != nil &&
        [object.identifier isEqualToString:_shownIdentifier];
    _shownIdentifier = [object.identifier copy];
    DUZFSPool *pool = [DUZFSPool poolOfObject:object];
    id<DUZFSManaging> zfs = [_storageManager zfs];
    BOOL making = object != nil && pool == nil && zfs != nil &&
        (object.type == DUStorageObjectTypeDevice ||
         object.type == DUStorageObjectTypePartition);
    _pool = pool;

    for (NSView *control in @[ _nameLabel, _nameField, _formatLabel,
                               _formatPopup, _typeLabel, _typePopup,
                               _deviceScroll, _summaryField, _createButton ]) {
        control.hidden = !making;
    }
    for (NSView *control in @[ _diskScroll, _scanField, _addButton,
                               _removeButton, _rebuildButton, _turnButton,
                               _deleteButton ]) {
        control.hidden = pool == nil;
    }
    if (pool != nil) {
        [self showPool:pool keeping:same];
    } else if (making) {
        _noteField.stringValue = @"";
        [self showDevicesFor:object keeping:same];
    } else {
        _noteField.stringValue = zfs == nil
            ? NSLocalizedString(@"ZFS is not installed on this system.", nil)
            : NSLocalizedString(
                  @"Select a disk to make a pool, or a pool to see its disks.",
                  nil);
    }
    _noteField.hidden = _noteField.stringValue.length == 0;
    [self updateControls];
}

- (void)showDevicesFor:(DUStorageObject *)object keeping:(BOOL)keep
{
    _devices = [[_storageManager zfs]
        usableDevicesIn:_storageManager.currentObjects];
    NSMutableSet<NSString *> *present = [NSMutableSet set];
    for (DUStorageObject *device in _devices) {
        [present addObject:device.identifier];
    }
    if (!keep) {
        _nameField.stringValue = NSLocalizedString(@"Pool", nil);
        [_formatPopup selectItemAtIndex:0];
        [_typePopup selectItemAtIndex:0];
        [_ticked removeAllObjects];
        [_ticked addObject:object.identifier];
    }
    [_ticked intersectSet:present];
    [_deviceTable reloadData];
}

- (void)showPool:(DUZFSPool *)pool keeping:(BOOL)keep
{
    _rows = [pool flattenedDisks];
    if (!keep) {
        _selectedToken = nil;
    }
    _noteField.stringValue = !pool.imported
        ? NSLocalizedString(
              @"This pool is ejected. Mount it to change its disks.", nil)
        : [NSString stringWithFormat:NSLocalizedString(
              @"The disks of \"%@\". Add disks for more space or safety, and "
              @"rebuild a disk that has failed.", nil), pool.displayName];
    DUZFSScan *scan = pool.scan;
    NSString *line = @"";
    if (scan.running) {
        line = [NSString stringWithFormat:scan.rebuilding
            ? NSLocalizedString(@"Rebuilding: %.0f %% done.", nil)
            : NSLocalizedString(@"Checking disks: %.0f %% done.", nil),
            scan.fraction * 100.0];
        if (scan.paused) {
            line = [line stringByAppendingFormat:@" %@",
                NSLocalizedString(@"Paused.", nil)];
        } else if (scan.timeLeft.length > 0) {
            line = [line stringByAppendingFormat:@" %@", scan.timeLeft];
        }
    }
    _scanField.stringValue = line;
    [_diskTable reloadData];
    NSUInteger index = NSNotFound;
    for (NSUInteger i = 0; i < _rows.count; i++) {
        if ([_rows[i].token isEqualToString:_selectedToken]) {
            index = i;
        }
    }
    if (index == NSNotFound) {
        _selectedToken = nil;
        [_diskTable deselectAll:nil];
    } else {
        [_diskTable selectRowIndexes:[NSIndexSet indexSetWithIndex:index]
                byExtendingSelection:NO];
    }
}

- (void)setControlsEnabled:(BOOL)enabled
{
    _externallyDisabled = !enabled;
    [self updateControls];
}

- (NSString *)layoutIdentifier
{
    return _typePopup.selectedItem.representedObject;
}

- (NSArray<DUStorageObject *> *)tickedDevices
{
    NSMutableArray<DUStorageObject *> *devices = [NSMutableArray array];
    for (DUStorageObject *device in _devices) {
        if ([_ticked containsObject:device.identifier]) {
            [devices addObject:device];
        }
    }
    return devices;
}

// The sentence below the disks: what the choice gives, or what is missing.
- (NSString *)summaryOfChoice
{
    NSArray<DUStorageObject *> *chosen = [self tickedDevices];
    NSString *layout = [self layoutIdentifier];
    NSUInteger minimum = [DUZFSAction minimumDisksForLayout:layout];
    if (chosen.count == 0) {
        return NSLocalizedString(@"Choose the disks to use.", nil);
    }
    if (chosen.count < minimum) {
        NSUInteger missing = minimum - chosen.count;
        return missing == 1
            ? NSLocalizedString(@"1 more disk is needed for this type.", nil)
            : [NSString stringWithFormat:NSLocalizedString(
                  @"%lu more disks are needed for this type.", nil),
                  (unsigned long)missing];
    }
    NSMutableArray<NSNumber *> *sizes = [NSMutableArray array];
    BOOL differ = NO;
    for (DUStorageObject *device in chosen) {
        differ = differ || SizeOfDevice(device) != SizeOfDevice(chosen.firstObject);
        [sizes addObject:@(SizeOfDevice(device))];
    }
    BOOL striped = [layout isEqualToString:kDUZFSLayoutStripe];
    NSUInteger mayFail = [layout isEqualToString:kDUZFSLayoutMirror]
        ? chosen.count - 1
        : (striped ? 0 : [layout substringFromIndex:5].integerValue);
    NSMutableString *summary = [NSMutableString stringWithFormat:
        NSLocalizedString(@"Usable space: %@.", nil), DUZFSSize(
            [DUZFSAction usableBytesForLayout:layout diskSizes:sizes])];
    [summary appendString:@" "];
    if (mayFail == 0) {
        [summary appendString:NSLocalizedString(@"No disk may fail.", nil)];
    } else if (mayFail == 1) {
        [summary appendString:NSLocalizedString(@"1 disk may fail.", nil)];
    } else {
        [summary appendFormat:NSLocalizedString(@"%lu disks may fail.", nil),
                 (unsigned long)mayFail];
    }
    if (differ && !striped) {
        [summary appendFormat:@" %@",
            NSLocalizedString(@"The smallest disk counts.", nil)];
    }
    return summary;
}

- (DUZFSDisk *)selectedDisk
{
    for (DUZFSDisk *disk in _rows) {
        if ([disk.token isEqualToString:_selectedToken]) {
            return disk;
        }
    }
    return nil;
}

- (NSUInteger)dataSetCount
{
    NSUInteger count = 0;
    for (DUZFSDisk *top in _pool.disks) {
        count += IsAuxiliaryGroup(top) ? 0 : 1;
    }
    return count;
}

- (BOOL)canRemoveDisk:(DUZFSDisk *)disk
{
    if (disk == nil) {
        return NO;
    }
    DUZFSDisk *group = disk.parent;
    if (group != nil && IsAuxiliaryGroup(group)) {
        return YES;
    }
    if (group != nil) {
        return [group.kind isEqualToString:kDUZFSLayoutMirror] &&
            group.children.count > 1;
    }
    for (DUZFSDisk *top in _pool.disks) {
        if ([top.kind hasPrefix:@"raidz"] || [top.kind isEqualToString:@"draid"]) {
            return NO;
        }
    }
    return !IsAuxiliaryGroup(disk) && [self dataSetCount] > 1;
}

- (void)updateControls
{
    BOOL busy = _runner.isRunning || _externallyDisabled;
    if ([self isMakingPool]) {
        _summaryField.stringValue = [self summaryOfChoice];
        NSUInteger minimum =
            [DUZFSAction minimumDisksForLayout:[self layoutIdentifier]];
        _createButton.enabled = !busy && _ticked.count >= minimum &&
            [DUParsing trimmedString:_nameField.stringValue].length > 0;
        _nameField.enabled = !busy;
        _formatPopup.enabled = !busy;
        _typePopup.enabled = !busy;
        _deviceTable.enabled = !busy;
    } else if (_pool != nil) {
        BOOL writable = _pool.imported && !_pool.readOnly && !busy;
        DUZFSDisk *disk = [self selectedDisk];
        BOOL leaf = disk != nil && ![disk isGroup];
        BOOL spare = disk.parent != nil && IsAuxiliaryGroup(disk.parent);
        BOOL off = leaf && disk.health == DUZFSHealthOffline;
        _addButton.enabled = writable;
        _removeButton.enabled = writable && [self canRemoveDisk:disk];
        _rebuildButton.enabled = writable && leaf && !spare;
        DUZFSSetButtonTitle(_turnButton, off
            ? NSLocalizedString(@"Turn On", nil)
            : NSLocalizedString(@"Turn Off", nil));
        _turnButton.enabled = writable && leaf && !spare &&
            (off || (IsLeafOnline(disk) && DataSurvivesWithout(disk)));
        _deleteButton.enabled = writable && !_pool.holdsRunningSystem;
        _deleteButton.toolTip = _pool.holdsRunningSystem
            ? NSLocalizedString(@"The running system is on this pool.", nil) : nil;
    }
    [self relayout];
}

- (void)typeChanged:(id)sender
{
    [self updateControls];
}

- (void)controlTextDidChange:(NSNotification *)notification
{
    [self updateControls];
}

#pragma mark - Tables

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    return (NSInteger)(tableView == _deviceTable ? _devices.count : _rows.count);
}

- (DUStorageObject *)objectWithDevicePath:(NSString *)path
{
    if (path == nil) {
        return nil;
    }
    for (DUStorageObject *root in _storageManager.currentObjects) {
        for (DUStorageObject *object in [root flattenObjects]) {
            if (([object isKindOfClass:[DUStorageDevice class]] &&
                 [((DUStorageDevice *)object).devicePath isEqualToString:path]) ||
                [object.backendPath isEqualToString:path]) {
                return object;
            }
        }
    }
    return nil;
}

- (NSString *)titleOfDevice:(DUStorageObject *)device
{
    if (device.type == DUStorageObjectTypePartition && device.parent != nil) {
        return [NSString stringWithFormat:NSLocalizedString(@"%@ on %@",
            @"partition on disk"), device.displayName, device.parent.displayName];
    }
    return device.displayName;
}

- (NSString *)nameOfDisk:(DUZFSDisk *)disk
{
    if ([disk isGroup]) {
        return [disk displayName];
    }
    DUStorageObject *object = [self objectWithDevicePath:disk.devicePath];
    return object != nil ? [self titleOfDevice:object] : [disk displayName];
}

- (BOOL)hasProblem:(DUZFSDisk *)disk
{
    return (disk.health != DUZFSHealthOnline &&
            ![disk.stateWord isEqualToString:@"AVAIL"]) ||
        disk.readErrors + disk.writeErrors + disk.checksumErrors > 0;
}

- (NSString *)statusOfDisk:(DUZFSDisk *)disk
{
    unsigned long long errors =
        disk.readErrors + disk.writeErrors + disk.checksumErrors;
    if (errors == 0) {
        return [disk localizedStatus];
    }
    return [NSString stringWithFormat:NSLocalizedString(@"%@, %llu errors", nil),
            [disk localizedStatus], errors];
}

- (id)tableView:(NSTableView *)tableView
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
    NSString *key = (NSString *)column.identifier;
    if (tableView == _deviceTable) {
        DUStorageObject *device = _devices[(NSUInteger)row];
        if ([key isEqualToString:@"use"]) {
            return @([_ticked containsObject:device.identifier]);
        }
        return [key isEqualToString:@"name"] ? [self titleOfDevice:device]
                                             : DUZFSSize(SizeOfDevice(device));
    }
    DUZFSDisk *disk = _rows[(NSUInteger)row];
    if ([key isEqualToString:@"name"]) {
        NSUInteger depth = 0;
        for (DUZFSDisk *up = disk.parent; up != nil; up = up.parent) {
            depth++;
        }
        return [[@"" stringByPaddingToLength:4 * depth withString:@" "
                             startingAtIndex:0]
            stringByAppendingString:[self nameOfDisk:disk]];
    }
    if ([key isEqualToString:@"size"]) {
        DUStorageObject *object = [self objectWithDevicePath:disk.devicePath];
        return object != nil ? DUZFSSize(SizeOfDevice(object)) : @"";
    }
    return [self statusOfDisk:disk];
}

// A disk and the partitions on it cannot be used together.
- (void)tickDevice:(DUStorageObject *)device on:(BOOL)on
{
    if (!on) {
        [_ticked removeObject:device.identifier];
        return;
    }
    for (DUStorageObject *other in _devices) {
        if ([other.parent.identifier isEqualToString:device.identifier] ||
            [device.parent.identifier isEqualToString:other.identifier]) {
            [_ticked removeObject:other.identifier];
        }
    }
    [_ticked addObject:device.identifier];
}

- (void)tableView:(NSTableView *)tableView
    setObjectValue:(id)value
    forTableColumn:(NSTableColumn *)column
               row:(NSInteger)row
{
    if (tableView != _deviceTable || row >= (NSInteger)_devices.count) {
        return;
    }
    [self tickDevice:_devices[(NSUInteger)row] on:[value boolValue]];
    [_deviceTable reloadData];
    [self updateControls];
}

- (BOOL)tableView:(NSTableView *)tableView
    shouldEditTableColumn:(NSTableColumn *)column
                      row:(NSInteger)row
{
    return tableView == _deviceTable &&
        [(NSString *)column.identifier isEqualToString:@"use"];
}

- (void)tableView:(NSTableView *)tableView
    willDisplayCell:(id)cell
     forTableColumn:(NSTableColumn *)column
                row:(NSInteger)row
{
    if (tableView == _diskTable && [cell respondsToSelector:@selector(setTextColor:)]) {
        [cell setTextColor:[self hasProblem:_rows[(NSUInteger)row]]
            ? [NSColor redColor] : [NSColor controlTextColor]];
    }
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    if (notification.object != _diskTable) {
        return;
    }
    NSInteger row = _diskTable.selectedRow;
    _selectedToken = row >= 0 && row < (NSInteger)_rows.count
        ? [_rows[(NSUInteger)row].token copy] : nil;
    DUZFSDisk *disk = [self selectedDisk];
    _diskTable.toolTip = disk == nil ? nil : [NSString stringWithFormat:
        NSLocalizedString(@"%@: %llu read, %llu write and %llu checksum errors",
                          nil),
        [self nameOfDisk:disk], disk.readErrors, disk.writeErrors,
        disk.checksumErrors];
    [self updateControls];
}

#pragma mark - Making a pool

- (void)createClicked:(id)sender
{
    NSString *name = [DUParsing trimmedString:_nameField.stringValue];
    NSArray<DUStorageObject *> *chosen = [self tickedDevices];
    NSString *layout = [self layoutIdentifier];
    NSString *problem = [DUZFSAction problemWithName:name forPool:YES];
    if (problem != nil) {
        NSRunAlertPanel(NSLocalizedString(@"Create RAID Set", nil), @"%@",
                        NSLocalizedString(@"OK", nil), nil, nil, problem);
        return;
    }
    NSString *password = nil;
    if (_formatPopup.indexOfSelectedItem == 1) {
        password = [DUPasswordPanel newPasswordForVolumeNamed:name];
        if (password == nil) {
            return;
        }
    }
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (DUStorageObject *device in chosen) {
        [names addObject:[self titleOfDevice:device]];
    }
    NSString *message = [NSString stringWithFormat:NSLocalizedString(
        @"Creating \"%@\" erases everything on these disks:\n\n%@", nil),
        name, [names componentsJoinedByString:@"\n"]];
    if (DUZFSConfirm(NSLocalizedString(@"Create RAID Set", nil), message,
                     NSLocalizedString(@"Create", nil))) {
        [_runner run:[DUZFSAction createPoolNamed:name layout:layout
                                          devices:chosen password:password]];
    }
}

#pragma mark - Looking after a pool

- (NSArray<DUStorageObject *> *)usableOrComplain
{
    NSArray<DUStorageObject *> *usable = [[_storageManager zfs]
        usableDevicesIn:_storageManager.currentObjects];
    if (usable.count == 0) {
        NSRunAlertPanel(NSLocalizedString(@"No Free Disk", nil), @"%@",
            NSLocalizedString(@"OK", nil), nil, nil, NSLocalizedString(
                @"Connect a disk that is not in use and try again.", nil));
    }
    // The choices preselected should not be a part of a built-in disk.
    NSMutableArray<DUStorageObject *> *external = [NSMutableArray array];
    NSMutableArray<DUStorageObject *> *others = [NSMutableArray array];
    for (DUStorageObject *device in usable) {
        BOOL whole = [device isKindOfClass:[DUStorageDevice class]] &&
            !((DUStorageDevice *)device).connectionIsInternal;
        [whole ? external : others addObject:device];
    }
    return [external arrayByAddingObjectsFromArray:others];
}

// Disks to add in one go: as many as a set of the pool has.
- (NSUInteger)disksPerSet
{
    for (DUZFSDisk *top in _pool.disks) {
        if (!IsAuxiliaryGroup(top)) {
            return [top isGroup] ? top.children.count : 1;
        }
    }
    return 1;
}

// The disk a second copy can be kept of, nil when none.
- (DUZFSDisk *)diskToMirror
{
    DUZFSDisk *selected = [self selectedDisk];
    if (selected != nil && ![selected isGroup] &&
        (selected.parent == nil ||
         [selected.parent.kind isEqualToString:kDUZFSLayoutMirror])) {
        return selected;
    }
    NSArray<DUZFSDisk *> *disks = _pool.disks;
    return disks.count == 1 && ![disks.firstObject isGroup]
        ? disks.firstObject : nil;
}

- (BOOL)hasRedundantSet
{
    for (DUZFSDisk *top in _pool.disks) {
        if ([top.kind isEqualToString:kDUZFSLayoutMirror] ||
            [top.kind hasPrefix:@"raidz"]) {
            return YES;
        }
    }
    return NO;
}

- (NSPopUpButton *)addDiskPopUpTo:(DUFormPanel *)panel
                            label:(NSString *)label
                          devices:(NSArray<DUStorageObject *> *)usable
                            index:(NSUInteger)index
{
    NSPopUpButton *popup = [panel addPopUpWithLabel:label];
    for (DUStorageObject *device in usable) {
        DUZFSAddChoice(popup, [self titleOfDevice:device]);
    }
    [popup selectItemAtIndex:(NSInteger)MIN(index, usable.count - 1)];
    return popup;
}

- (void)addClicked:(id)sender
{
    NSArray<DUStorageObject *> *usable = [self usableOrComplain];
    if (usable.count == 0) {
        return;
    }
    NSUInteger perSet = [self disksPerSet];
    DUZFSDisk *mirrored = [self diskToMirror];
    BOOL canGrow = usable.count >= perSet;
    DUZFSPool *pool = _pool;

    DUFormPanel *panel = [[DUFormPanel alloc]
        initWithTitle:NSLocalizedString(@"Add Disks", nil)];
    NSButton *space = canGrow ? [panel addRadio:NSLocalizedString(
        @"Add storage space", nil)] : nil;
    NSButton *copy = mirrored == nil ? nil : [panel addRadio:[NSString
        stringWithFormat:NSLocalizedString(@"Keep a second copy of %@", nil),
        [self nameOfDisk:mirrored]]];
    NSButton *spare = [self hasRedundantSet] ? [panel addRadio:NSLocalizedString(
        @"Use as a spare that takes over when a disk fails", nil)] : nil;
    NSButton *chosen = space ?: (copy ?: spare);
    if (chosen == nil) {
        NSRunAlertPanel(NSLocalizedString(@"Add Disks", nil), @"%@",
            NSLocalizedString(@"OK", nil), nil, nil, [NSString stringWithFormat:
                NSLocalizedString(@"This pool grows by %lu disks at a time.", nil),
                (unsigned long)perSet]);
        return;
    }
    chosen.state = NSOnState;
    NSUInteger popupCount = space != nil ? perSet : 1;
    NSMutableArray<NSPopUpButton *> *popups = [NSMutableArray array];
    for (NSUInteger i = 0; i < popupCount; i++) {
        [popups addObject:[self addDiskPopUpTo:panel
            label:popupCount == 1 ? NSLocalizedString(@"Disk:", nil)
                : [NSString stringWithFormat:NSLocalizedString(@"Disk %lu:", nil),
                   (unsigned long)(i + 1)]
            devices:usable index:i]];
    }
    // Only more space takes a whole set of disks.
    void (^update)(void) = ^{
        for (NSUInteger i = 1; i < popups.count; i++) {
            popups[i].enabled = space.state == NSOnState;
        }
    };
    panel.radioChanged = update;
    update();
    NSArray<DUStorageObject *> *(^selection)(void) = ^NSArray * {
        NSMutableArray *devices = [NSMutableArray array];
        NSUInteger count = space.state == NSOnState ? popups.count : 1;
        for (NSUInteger i = 0; i < count; i++) {
            [devices addObject:usable[(NSUInteger)popups[i].indexOfSelectedItem]];
        }
        return devices;
    };
    panel.validate = ^NSString * {
        NSMutableSet *seen = [NSMutableSet set];
        for (DUStorageObject *device in selection()) {
            if ([seen containsObject:device.identifier] ||
                [seen containsObject:device.parent.identifier ?: @""]) {
                return NSLocalizedString(@"Choose each disk only once.", nil);
            }
            [seen addObject:device.identifier];
        }
        return nil;
    };
    if ([panel runWithButton:NSLocalizedString(@"Add", nil)] != DUFormPanelOK) {
        return;
    }
    NSArray<DUStorageObject *> *devices = selection();
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (DUStorageObject *device in devices) {
        [names addObject:[self titleOfDevice:device]];
    }
    NSString *message = [NSString stringWithFormat:NSLocalizedString(
        @"Everything on these disks is erased:\n\n%@", nil),
        [names componentsJoinedByString:@"\n"]];
    if (!DUZFSConfirm(NSLocalizedString(@"Add Disks", nil), message,
                      NSLocalizedString(@"Add", nil))) {
        return;
    }
    DUZFSAction *action = nil;
    if (space.state == NSOnState) {
        action = [DUZFSAction addSpaceToPool:pool devices:devices];
    } else if (copy.state == NSOnState) {
        action = [DUZFSAction mirrorDisk:mirrored ofPool:pool
                                    with:devices.firstObject];
    } else {
        action = [DUZFSAction addSpareToPool:pool device:devices.firstObject];
    }
    [_runner run:action];
}

- (void)removeClicked:(id)sender
{
    DUZFSDisk *disk = [self selectedDisk];
    if (disk != nil && DUZFSConfirm(NSLocalizedString(@"Remove Disk", nil),
            [NSString stringWithFormat:NSLocalizedString(
                @"Remove \"%@\" from \"%@\"?", nil), [self nameOfDisk:disk],
                _pool.displayName],
            NSLocalizedString(@"Remove", nil))) {
        [_runner run:[DUZFSAction removeDisk:disk ofPool:_pool]];
    }
}

- (void)rebuildClicked:(id)sender
{
    DUZFSDisk *disk = [self selectedDisk];
    NSArray<DUStorageObject *> *usable = disk != nil ? [self usableOrComplain] : @[];
    if (usable.count == 0) {
        return;
    }
    DUZFSPool *pool = _pool;
    DUFormPanel *panel = [[DUFormPanel alloc]
        initWithTitle:NSLocalizedString(@"Rebuild Disk", nil)];
    [panel addNote:[NSString stringWithFormat:NSLocalizedString(
        @"The data of \"%@\" is rebuilt on the disk you choose. Everything on "
        @"that disk is erased.", nil), [self nameOfDisk:disk]]];
    NSPopUpButton *popup = [self addDiskPopUpTo:panel
        label:NSLocalizedString(@"New Disk:", nil) devices:usable index:0];
    if ([panel runWithButton:NSLocalizedString(@"Rebuild", nil)] ==
        DUFormPanelOK) {
        [_runner run:[DUZFSAction replaceDisk:disk ofPool:pool
            with:usable[(NSUInteger)popup.indexOfSelectedItem]]];
    }
}

- (void)turnClicked:(id)sender
{
    DUZFSDisk *disk = [self selectedDisk];
    if (disk != nil) {
        [_runner run:[DUZFSAction turnDisk:disk ofPool:_pool
            on:disk.health == DUZFSHealthOffline]];
    }
}

- (NSString *)deletionWarning
{
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (DUZFSVolume *volume in DUZFSVolumesOfObject(_pool)) {
        [names addObject:volume.displayName ?: @""];
    }
    return [NSString stringWithFormat:NSLocalizedString(
        @"Delete \"%@\"? Its volumes (%@), their files and snapshots are "
        @"destroyed. This cannot be undone.", nil), _pool.displayName,
        names.count > 0 ? [names componentsJoinedByString:@", "]
                        : NSLocalizedString(@"None", nil)];
}

- (void)deleteClicked:(id)sender
{
    if (_pool != nil && DUZFSConfirm(NSLocalizedString(@"Delete Pool", nil),
                                     [self deletionWarning],
                                     NSLocalizedString(@"Delete", nil))) {
        [_runner run:[DUZFSAction deletePool:_pool]];
    }
}

@end

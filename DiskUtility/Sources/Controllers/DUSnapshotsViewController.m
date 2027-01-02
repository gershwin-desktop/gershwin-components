/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUSnapshotsViewController.h"

#import "AppearanceMetrics.h"
#import "DUErrors.h"
#import "DUOperationLogView.h"
#import "DUPaneView.h"
#import "DUPoolMapView.h"
#import "DUStorageCapabilities.h"
#import "DUStorageManager.h"
#import "DUStorageObject.h"
#import "DUZFSAction.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"

@interface DUSnapshotsViewController ()
    <NSTableViewDataSource, NSTableViewDelegate>

@property (nonatomic, strong) DUStorageManager *storageManager;
@property (nonatomic, strong) DUOperationLogView *logView;
@property (nonatomic, strong) DUZFSRunner *runner;
@property (nonatomic, strong, readwrite) NSView *view;

@property (nonatomic, strong) NSTextField *noteField;
@property (nonatomic, strong) NSScrollView *scrollView;
@property (nonatomic, strong) NSTableView *table;
@property (nonatomic, strong) NSButton *addButton;
@property (nonatomic, strong) NSButton *removeButton;
@property (nonatomic, strong) NSButton *browseButton;
@property (nonatomic, strong) NSButton *cloneButton;
@property (nonatomic, strong) NSButton *restoreButton;

@property (nonatomic, strong) DUZFSVolume *volume;
@property (nonatomic, copy) NSArray<DUZFSSnapshot *> *snapshots; // newest first
@property (nonatomic, strong) NSDateFormatter *dateFormatter;
@property (nonatomic, copy) NSString *loadedIdentifier;
@property (nonatomic) unsigned long long loadedUsedBytes;
@property (nonatomic) unsigned long long loadedSnapshotBytes;
// Answers of older requests are dropped.
@property (nonatomic) NSUInteger generation;
@property (nonatomic) BOOL externallyDisabled;
@end

@implementation DUSnapshotsViewController

- (NSArray<NSArray *> *)columns
{
    return @[
        @[ @"name", NSLocalizedString(@"Name", nil), @45 ],
        @[ @"date", NSLocalizedString(@"Date", nil), @36 ],
        @[ @"size", NSLocalizedString(@"Size", nil), @19 ],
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
    _snapshots = @[];
    _runner = [[DUZFSRunner alloc] initWithStorageManager:manager
                                                  logView:logView];
    __weak DUSnapshotsViewController *weakSelf = self;
    _runner.stateChanged = ^{
        [weakSelf updateButtons];
    };
    _dateFormatter = [[NSDateFormatter alloc] init];
    _dateFormatter.dateStyle = NSDateFormatterMediumStyle;
    _dateFormatter.timeStyle = NSDateFormatterShortStyle;

    DUPaneView *pane =
        [[DUPaneView alloc] initWithFrame:NSMakeRect(0, 0, 440, 250)];
    pane.layoutOwner = self;
    pane.layoutSelector = @selector(relayout);
    pane.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _view = pane;

    _noteField = DUZFSNote(NSLocalizedString(
        @"A snapshot keeps the volume as it is now. It takes space only for "
        @"what changes afterwards.", nil));
    NSScrollView *scroll = nil;
    _table = DUZFSTable([self columns], self, &scroll);
    _scrollView = scroll;
    _table.allowsMultipleSelection = YES;
    NSTableColumn *size = [_table tableColumnWithIdentifier:@"size"];
    size.headerToolTip = NSLocalizedString(
        @"The space that deleting a snapshot frees.", nil);

    _addButton = DUZFSSmallButton(@"+", self, @selector(takeSnapshot:));
    _removeButton = DUZFSSmallButton(@"-", self, @selector(removeClicked:));
    _browseButton = DUZFSButton(NSLocalizedString(@"Browse", nil), self,
                                @selector(browseClicked:));
    _cloneButton = DUZFSButton(NSLocalizedString(@"New Volume...", nil), self,
                              @selector(copyClicked:));
    _restoreButton = DUZFSButton(NSLocalizedString(@"Restore...", nil), self,
                                 @selector(restoreClicked:));
    for (NSView *subview in @[ _noteField, _scrollView, _addButton,
                               _removeButton, _browseButton, _cloneButton,
                               _restoreButton ]) {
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
    CGFloat buttons = DUZFSLayoutButtons(
        @[ _addButton, _removeButton, _browseButton, _cloneButton ],
        _restoreButton, width);
    CGFloat bottom = buttons + METRICS_SPACE_8;
    _scrollView.frame = NSMakeRect(side, bottom, inner,
                                   MAX(top - METRICS_SPACE_8 - bottom, 0));
    DUZFSFitColumns(_table, [self columns]);
}

#pragma mark - State

- (void)refreshForObject:(DUStorageObject *)object
            capabilities:(DUStorageCapabilities *)capabilities
{
    DUZFSVolume *volume = [object isKindOfClass:[DUZFSVolume class]]
        ? (DUZFSVolume *)object : nil;
    BOOL same = volume != nil &&
        [volume.identifier isEqualToString:_loadedIdentifier];
    BOOL changed = volume.usedBytes != _loadedUsedBytes ||
        volume.snapshotBytes != _loadedSnapshotBytes;
    _volume = volume;
    if (!same) {
        _snapshots = @[];
        [_table reloadData];
        [_table deselectAll:nil];
    }
    if (volume == nil) {
        _loadedIdentifier = nil;
        _generation++;
    } else if (!same || changed) {
        [self reload];
    }
    [self updateButtons];
}

- (void)setControlsEnabled:(BOOL)enabled
{
    _externallyDisabled = !enabled;
    [self updateButtons];
}

#pragma mark - Loading

- (void)reload
{
    DUZFSVolume *volume = _volume;
    if (volume == nil) {
        return;
    }
    _loadedIdentifier = [volume.identifier copy];
    _loadedUsedBytes = volume.usedBytes;
    _loadedSnapshotBytes = volume.snapshotBytes;
    NSUInteger generation = ++_generation;
    id<DUZFSManaging> zfs = [_storageManager zfs];
    __weak DUSnapshotsViewController *weakSelf = self;
    NSThread *worker = [[NSThread alloc] initWithBlock:^{
        @autoreleasepool {
            NSError *error = nil;
            NSArray *found = [zfs snapshotsOfVolume:volume error:&error];
            NSMutableDictionary *answer = [NSMutableDictionary dictionary];
            answer[@"generation"] = @(generation);
            answer[@"snapshots"] = found ?: @[];
            if (found == nil) {
                answer[@"error"] = DUErrorAlertText(error);
            }
            [weakSelf performSelectorOnMainThread:@selector(loaded:)
                                       withObject:answer
                                    waitUntilDone:NO];
        }
    }];
    [worker start];
}

- (void)loaded:(NSDictionary *)answer
{
    if ([answer[@"generation"] unsignedIntegerValue] != _generation) {
        return;
    }
    if (answer[@"error"] != nil) {
        [_logView appendLine:answer[@"error"]];
    }
    NSSet<NSString *> *selected = [NSSet setWithArray:
        [[self selectedSnapshots] valueForKey:@"fullName"]];
    _snapshots = [[answer[@"snapshots"] reverseObjectEnumerator] allObjects];
    [_table reloadData];
    NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
    for (NSUInteger i = 0; i < _snapshots.count; i++) {
        if ([selected containsObject:_snapshots[i].fullName]) {
            [rows addIndex:i];
        }
    }
    if (rows.count > 0) {
        [_table selectRowIndexes:rows byExtendingSelection:NO];
    } else {
        [_table deselectAll:nil];
    }
    [self updateButtons];
}

- (NSArray<DUZFSSnapshot *> *)selectedSnapshots
{
    NSMutableArray<DUZFSSnapshot *> *selected = [NSMutableArray array];
    NSIndexSet *rows = _table.selectedRowIndexes;
    for (NSUInteger row = rows.firstIndex; row != NSNotFound;
         row = [rows indexGreaterThanIndex:row]) {
        if (row < _snapshots.count) {
            [selected addObject:_snapshots[row]];
        }
    }
    return selected;
}

- (void)updateButtons
{
    NSArray<DUZFSSnapshot *> *selected = [self selectedSnapshots];
    BOOL busy = _runner.isRunning || _externallyDisabled;
    DUZFSPool *pool = [DUZFSPool poolOfObject:_volume];
    BOOL writable = _volume != nil && !pool.readOnly && !busy;
    BOOL one = selected.count == 1;

    _addButton.enabled = writable;
    _addButton.toolTip = NSLocalizedString(@"Take a snapshot", nil);
    _removeButton.enabled = writable && selected.count > 0;
    _removeButton.toolTip = NSLocalizedString(@"Delete snapshots", nil);
    _browseButton.enabled = one && !busy &&
        [[_storageManager zfs] folderOfSnapshot:selected.firstObject
                                             of:_volume] != nil;
    _browseButton.toolTip = _volume != nil && !_volume.mounted
        ? NSLocalizedString(@"Mount the volume to look into its snapshots.", nil)
        : nil;
    _cloneButton.enabled = writable && one;
    _restoreButton.enabled = writable && one && !_volume.systemVolume &&
        !_volume.locked;
    _restoreButton.toolTip = _volume.systemVolume
        ? NSLocalizedString(@"The running system needs this volume.", nil) : nil;
}

#pragma mark - Table

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    return (NSInteger)_snapshots.count;
}

- (id)tableView:(NSTableView *)tableView
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
    DUZFSSnapshot *snapshot = _snapshots[(NSUInteger)row];
    NSString *key = (NSString *)column.identifier;
    if ([key isEqualToString:@"name"]) {
        return snapshot.name;
    }
    if ([key isEqualToString:@"date"]) {
        return [_dateFormatter stringFromDate:snapshot.creationDate];
    }
    return DUZFSSize(snapshot.uniqueBytes);
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    [self updateButtons];
}

#pragma mark - Actions

- (void)run:(DUZFSAction *)action
{
    __weak DUSnapshotsViewController *weakSelf = self;
    [_runner run:action handled:nil completion:^(NSError *error) {
        // The list is read again after a failure too; it may have changed.
        (void)error;
        [weakSelf reload];
    }];
}

// Names of snapshots that cannot be deleted, each with its reason; nil when
// all of them can go.
- (NSString *)reasonAgainstDeleting:(NSArray<DUZFSSnapshot *> *)snapshots
{
    NSMutableArray<NSString *> *reasons = [NSMutableArray array];
    for (DUZFSSnapshot *snapshot in snapshots) {
        if (snapshot.holdCount > 0) {
            [reasons addObject:[NSString stringWithFormat:NSLocalizedString(
                @"\"%@\" is held and cannot be deleted.", nil), snapshot.name]];
        } else if (snapshot.clones.count > 0) {
            [reasons addObject:[NSString stringWithFormat:NSLocalizedString(
                @"\"%@\" cannot be deleted, the volume \"%@\" was made from it.",
                nil), snapshot.name,
                [snapshot.clones componentsJoinedByString:@", "]]];
        }
    }
    return reasons.count > 0 ? [reasons componentsJoinedByString:@"\n"] : nil;
}

// What is wrong with a name for a new snapshot.
- (NSString *)problemWithSnapshotName:(NSString *)name
{
    NSString *problem = [DUZFSAction problemWithName:name forPool:NO];
    if (problem != nil) {
        return problem;
    }
    for (DUZFSSnapshot *snapshot in _snapshots) {
        if ([snapshot.name isEqualToString:name]) {
            return NSLocalizedString(@"A snapshot of this name already exists.",
                                     nil);
        }
    }
    return nil;
}

- (NSString *)defaultSnapshotName
{
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"yyyy-MM-dd HH.mm";
    return [formatter stringFromDate:[NSDate date]];
}

- (void)takeSnapshot:(id)sender
{
    if (_volume == nil) {
        return;
    }
    DUFormPanel *panel = [[DUFormPanel alloc]
        initWithTitle:NSLocalizedString(@"New Snapshot", nil)];
    NSTextField *name = [panel addFieldWithLabel:NSLocalizedString(@"Name:", nil)
                                           value:[self defaultSnapshotName]];
    __weak DUSnapshotsViewController *weakSelf = self;
    panel.validate = ^NSString * {
        return [weakSelf problemWithSnapshotName:name.stringValue];
    };
    if ([panel runWithButton:NSLocalizedString(@"Take Snapshot", nil)] ==
        DUFormPanelOK) {
        [self run:[DUZFSAction takeSnapshotNamed:name.stringValue of:_volume]];
    }
}

- (void)removeClicked:(id)sender
{
    NSArray<DUZFSSnapshot *> *selected = [self selectedSnapshots];
    if (selected.count == 0) {
        return;
    }
    NSString *reason = [self reasonAgainstDeleting:selected];
    if (reason != nil) {
        NSRunAlertPanel(NSLocalizedString(@"Delete Snapshots", nil), @"%@",
                        NSLocalizedString(@"OK", nil), nil, nil, reason);
        return;
    }
    NSString *message = selected.count == 1
        ? [NSString stringWithFormat:NSLocalizedString(
              @"The snapshot \"%@\" is deleted. This cannot be undone.", nil),
              selected.firstObject.name]
        : [NSString stringWithFormat:NSLocalizedString(
              @"%lu snapshots are deleted. This cannot be undone.", nil),
              (unsigned long)selected.count];
    if (DUZFSConfirm(NSLocalizedString(@"Delete Snapshots", nil), message,
                     NSLocalizedString(@"Delete", nil))) {
        [self run:[DUZFSAction deleteSnapshots:selected of:_volume]];
    }
}

- (void)browseClicked:(id)sender
{
    NSString *folder = [[_storageManager zfs]
        folderOfSnapshot:[self selectedSnapshots].firstObject of:_volume];
    if (folder != nil && ![[NSWorkspace sharedWorkspace] openFile:folder]) {
        [_logView appendLine:[NSString stringWithFormat:
            NSLocalizedString(@"Could not open \"%@\".", nil), folder]];
    }
}

- (void)copyClicked:(id)sender
{
    DUZFSSnapshot *snapshot = [self selectedSnapshots].firstObject;
    if (snapshot == nil) {
        return;
    }
    DUFormPanel *panel = [[DUFormPanel alloc]
        initWithTitle:NSLocalizedString(@"New Volume from Snapshot", nil)];
    NSTextField *name = [panel addFieldWithLabel:NSLocalizedString(@"Name:", nil)
        value:[NSString stringWithFormat:NSLocalizedString(@"%@ copy", nil),
                        _volume.displayName]];
    DUZFSPool *pool = [DUZFSPool poolOfObject:_volume];
    NSArray<NSString *> *taken = [pool.children valueForKey:@"displayName"];
    panel.validate = ^NSString * {
        NSString *problem =
            [DUZFSAction problemWithName:name.stringValue forPool:NO];
        if (problem != nil) {
            return problem;
        }
        return [taken containsObject:name.stringValue]
            ? NSLocalizedString(@"A volume of this name already exists.", nil)
            : nil;
    };
    if ([panel runWithButton:NSLocalizedString(@"Create", nil)] ==
        DUFormPanelOK) {
        [self run:[DUZFSAction copySnapshot:snapshot of:_volume
                              toVolumeNamed:name.stringValue]];
    }
}

// What restoring to a snapshot destroys.
- (NSString *)restoreWarningForSnapshot:(DUZFSSnapshot *)snapshot
{
    NSUInteger newer = [_snapshots indexOfObjectIdenticalTo:snapshot];
    NSMutableString *warning = [NSMutableString stringWithFormat:
        NSLocalizedString(
            @"\"%@\" goes back to the snapshot \"%@\". Everything changed since "
            @"is lost.", nil), _volume.displayName, snapshot.name];
    if (newer != NSNotFound && newer > 0) {
        [warning appendFormat:NSLocalizedString(
            @" The newer snapshots (%lu) are deleted.", nil),
            (unsigned long)newer];
    }
    return warning;
}

- (void)restoreClicked:(id)sender
{
    DUZFSSnapshot *snapshot = [self selectedSnapshots].firstObject;
    if (snapshot == nil) {
        return;
    }
    NSUInteger newer = [_snapshots indexOfObjectIdenticalTo:snapshot];
    NSString *reason = [self reasonAgainstDeleting:
        [_snapshots subarrayWithRange:NSMakeRange(0, newer)]];
    if (reason != nil) {
        NSRunAlertPanel(NSLocalizedString(@"Restore", nil), @"%@",
                        NSLocalizedString(@"OK", nil), nil, nil, reason);
        return;
    }
    if (DUZFSConfirm(NSLocalizedString(@"Restore Volume", nil),
                     [self restoreWarningForSnapshot:snapshot],
                     NSLocalizedString(@"Restore", nil))) {
        [self run:[DUZFSAction restoreVolume:_volume toSnapshot:snapshot]];
    }
}

@end

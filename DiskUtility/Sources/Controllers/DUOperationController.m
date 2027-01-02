/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUOperationController.h"

#import "DUEraseViewController.h"
#import "DUFirstAidViewController.h"
#import "DUOperationLogView.h"
#import "DUPartitionViewController.h"
#import "DURAIDViewController.h"
#import "DURestoreViewController.h"
#import "DUSnapshotsViewController.h"
#import "DUVolumesViewController.h"
#import "AppearanceMetrics.h"
#import "DUStorageCapabilities.h"
#import "DUStorageManager.h"
#import "DUStorageObject.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"

NSString *const DUTabFirstAid = @"firstaid";
NSString *const DUTabErase = @"erase";
NSString *const DUTabPartition = @"partition";
NSString *const DUTabVolumes = @"volumes";
NSString *const DUTabSnapshots = @"snapshots";
NSString *const DUTabRAID = @"raid";
NSString *const DUTabRestore = @"restore";

@interface DUOperationController () <NSTabViewDelegate>
@property (nonatomic, strong, readwrite) NSTabView *tabView;
@property (nonatomic, strong, readwrite) DUOperationLogView *logView;
@property (nonatomic, strong) DUStorageManager *storageManager;
@property (nonatomic, strong) DUFirstAidViewController *firstAidPane_;
@property (nonatomic, strong) DUEraseViewController *erasePane_;
@property (nonatomic, strong) DUPartitionViewController *partitionPane_;
@property (nonatomic, strong) DURestoreViewController *restorePane_;
@property (nonatomic, strong) DURAIDViewController *raidPane_;
@property (nonatomic, strong) DUVolumesViewController *volumesPane_;
@property (nonatomic, strong) DUSnapshotsViewController *snapshotsPane_;
@end

// GNUstep's NSTabViewItem has no enabled state; the Eau theme adds one so
// that the tab is drawn gray.
@interface NSTabViewItem (EauEnabled)
- (void)setEnabled:(BOOL)flag;
@end

@implementation DUOperationController {
    // Every tab item ever made, whether it is in the tab view or not.
    NSMutableDictionary<NSString *, NSTabViewItem *> *_items;
    NSMutableSet<NSString *> *_disabledTabs;
    // Set while the shown tab has to change although none is usable.
    BOOL _forcingSelection;
    BOOL _controlsEnabled;
    // The RAID tab's view for good. The tab view keeps unretained pointers to
    // the views of its items, so a view it has seen must not be replaced.
    NSView *_raidContainer;
}

- (instancetype)initWithStorageManager:(DUStorageManager *)manager
{
    NSParameterAssert(manager != nil);
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _storageManager = manager;
    _items = [NSMutableDictionary dictionary];
    _disabledTabs = [NSMutableSet set];
    _controlsEnabled = YES;

    _logView = [[DUOperationLogView alloc] init];

    _tabView = [[NSTabView alloc]
        initWithFrame:NSMakeRect(0, 0, 400, 300)];
    _tabView.autoresizingMask =
        NSViewWidthSizable | NSViewHeightSizable;
    _tabView.delegate = self;

    _firstAidPane_ =
        [[DUFirstAidViewController alloc]
            initWithStorageManager:manager logView:_logView];
    _erasePane_ =
        [[DUEraseViewController alloc]
            initWithStorageManager:manager logView:_logView];
    _partitionPane_ =
        [[DUPartitionViewController alloc]
            initWithStorageManager:manager logView:_logView];
    _restorePane_ =
        [[DURestoreViewController alloc]
            initWithStorageManager:manager logView:_logView];

    [self addItem:DUTabFirstAid
            label:NSLocalizedString(@"First Aid", nil)
             view:_firstAidPane_.view];
    [self addItem:DUTabErase
            label:NSLocalizedString(@"Erase", nil)
             view:_erasePane_.view];
    [self addItem:DUTabPartition
            label:NSLocalizedString(@"Partition", nil)
             view:_partitionPane_.view];
    // Stays an empty, unusable tab where there is no ZFS.
    _raidContainer = [[NSView alloc] init];
    [self addItem:DUTabRAID
            label:NSLocalizedString(@"RAID", nil)
             view:_raidContainer];
    [self addItem:DUTabRestore
            label:NSLocalizedString(@"Restore", nil)
             view:_restorePane_.view];
    for (NSString *identifier in [self tabIdentifiersForObject:nil]) {
        [_tabView addTabViewItem:_items[identifier]];
    }
    return self;
}

- (void)addItem:(NSString *)identifier
          label:(NSString *)label
           view:(NSView *)view
{
    NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:identifier];
    item.label = label;
    [self installView:view inItem:item];
    _items[identifier] = item;
}

- (void)installView:(NSView *)view inItem:(NSTabViewItem *)item
{
    // Tab-content sizing trap: panes are built against placeholder frames;
    // sizing them to the real content rect BEFORE installation lets their
    // top-down row math land correctly, and DUPaneView keeps them correct
    // across later resizes.
    NSRect contentRect = [self.tabView contentRect];
    view.frame = NSMakeRect(0, 0, contentRect.size.width,
                            contentRect.size.height);
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    item.view = view;
}

// The ZFS panes are made when ZFS first shows up: the tools may be missing at
// launch and installed later.
- (void)makeZFSPanes
{
    if (_raidPane_ != nil || [self.storageManager zfs] == nil) {
        return;
    }
    _raidPane_ = [[DURAIDViewController alloc]
        initWithStorageManager:self.storageManager logView:_logView];
    _volumesPane_ = [[DUVolumesViewController alloc]
        initWithStorageManager:self.storageManager logView:_logView];
    _snapshotsPane_ = [[DUSnapshotsViewController alloc]
        initWithStorageManager:self.storageManager logView:_logView];
    _raidPane_.view.frame = _raidContainer.bounds;
    _raidPane_.view.autoresizingMask =
        NSViewWidthSizable | NSViewHeightSizable;
    [_raidContainer addSubview:_raidPane_.view];
    [self addItem:DUTabVolumes
            label:NSLocalizedString(@"Volumes", nil)
             view:_volumesPane_.view];
    [self addItem:DUTabSnapshots
            label:NSLocalizedString(@"Snapshots", nil)
             view:_snapshotsPane_.view];
    [_raidPane_ setControlsEnabled:_controlsEnabled];
    [_volumesPane_ setControlsEnabled:_controlsEnabled];
    [_snapshotsPane_ setControlsEnabled:_controlsEnabled];
}

// Every list keeps the order of the master list in -masterOrder, which is what
// lets the tabs be inserted and removed one by one.
- (NSArray<NSString *> *)tabIdentifiersForObject:(DUStorageObject *)object
{
    if (_raidPane_ != nil && [object isKindOfClass:[DUZFSPool class]]) {
        return @[ DUTabFirstAid, DUTabVolumes, DUTabRAID, DUTabRestore ];
    }
    if (_raidPane_ != nil && [object isKindOfClass:[DUZFSVolume class]]) {
        return @[ DUTabFirstAid, DUTabErase, DUTabVolumes, DUTabSnapshots,
                  DUTabRestore ];
    }
    return @[ DUTabFirstAid, DUTabErase, DUTabPartition, DUTabRAID,
              DUTabRestore ];
}

- (NSArray<NSString *> *)masterOrder
{
    return @[ DUTabFirstAid, DUTabErase, DUTabPartition, DUTabVolumes,
              DUTabSnapshots, DUTabRAID, DUTabRestore ];
}

- (void)showTabs:(NSArray<NSString *> *)wanted
{
    NSArray<NSString *> *order = [self masterOrder];
    NSString *selected = self.tabView.selectedTabViewItem.identifier;
    for (NSString *identifier in wanted) {
        if ([self.tabView indexOfTabViewItemWithIdentifier:identifier]
                != NSNotFound) {
            continue;
        }
        NSInteger index = 0;
        for (NSTabViewItem *item in self.tabView.tabViewItems) {
            if ([order indexOfObject:item.identifier] <
                    [order indexOfObject:identifier]) {
                index++;
            }
        }
        [self.tabView insertTabViewItem:_items[identifier] atIndex:index];
    }

    NSString *target = nil;
    if ([wanted containsObject:selected] &&
        ![_disabledTabs containsObject:selected]) {
        target = selected;
    }
    for (NSString *identifier in wanted) {
        if (target == nil && ![_disabledTabs containsObject:identifier]) {
            target = identifier;
        }
    }
    if (target == nil) {
        target = [wanted containsObject:selected] ? selected : wanted.firstObject;
    }
    if (![target isEqualToString:
            self.tabView.selectedTabViewItem.identifier]) {
        _forcingSelection = YES;
        [self.tabView selectTabViewItem:_items[target]];
        _forcingSelection = NO;
    }

    for (NSTabViewItem *item in [self.tabView.tabViewItems copy]) {
        if (![wanted containsObject:item.identifier]) {
            [self.tabView removeTabViewItem:item];
        }
    }
    [self.tabView setNeedsDisplay:YES];
}

- (void)setTab:(NSString *)identifier usable:(BOOL)usable
{
    if (usable) {
        [_disabledTabs removeObject:identifier];
    } else {
        [_disabledTabs addObject:identifier];
    }
    NSTabViewItem *item = _items[identifier];
    if ([item respondsToSelector:@selector(setEnabled:)]) {
        [item setEnabled:usable];
    }
}

- (void)refreshForObject:(DUStorageObject *)object
              capabilities:(DUStorageCapabilities *)capabilities
{
    [self makeZFSPanes];
    DUZFSPool *pool = [object isKindOfClass:[DUZFSPool class]]
        ? (DUZFSPool *)object : nil;
    DUZFSVolume *volume = [object isKindOfClass:[DUZFSVolume class]]
        ? (DUZFSVolume *)object : nil;
    BOOL zfs = _raidPane_ != nil;

    /* Partitioning always targets a whole device. When the selection is one
     * of its volumes or partitions, walk up to the owning device so its
     * Partition tab shows the parent disk's map (the apply path warns that
     * the whole disk is rewritten). Devices themselves pass through; RAID
     * sets have no device ancestor and stay disabled. */
    DUStorageObject *partitionTarget = volume == nil && pool == nil
        ? object : nil;
    while (partitionTarget != nil &&
           partitionTarget.type != DUStorageObjectTypeDevice) {
        partitionTarget = partitionTarget.parent;
    }
    BOOL canPartition = partitionTarget.capabilities.canPartition;

    [self setTab:DUTabFirstAid
          usable:capabilities.canVerify || capabilities.canRepair ||
                 capabilities.canRepairPermissions];
    [self setTab:DUTabErase usable:capabilities.canErase];
    [self setTab:DUTabPartition usable:canPartition];
    [self setTab:DUTabRAID
          usable:zfs && (pool != nil || capabilities.canCreateRAID)];
    // A pool can receive a copy of a volume.
    [self setTab:DUTabRestore
          usable:capabilities.canRestore || pool.imported];
    [self setTab:DUTabVolumes
          usable:volume != nil || pool.imported];
    [self setTab:DUTabSnapshots usable:volume != nil && !volume.virtualDisk];

    [_firstAidPane_ refreshForObject:object capabilities:capabilities];
    [_erasePane_ refreshForObject:object capabilities:capabilities];
    // nil clears a pane so a stale disk never lingers behind the tab.
    [_partitionPane_ refreshForObject:canPartition ? partitionTarget : nil
                         capabilities:canPartition
                             ? partitionTarget.capabilities : nil];
    [_restorePane_ refreshForObject:object capabilities:capabilities];
    [_raidPane_ refreshForObject:object capabilities:capabilities];
    [_volumesPane_ refreshForObject:pool != nil || volume != nil
                                        ? object : nil
                       capabilities:capabilities];
    [_snapshotsPane_ refreshForObject:volume
                         capabilities:volume != nil ? capabilities : nil];

    [self showTabs:[self tabIdentifiersForObject:object]];
}

- (void)setControlsEnabled:(BOOL)enabled
{
    _controlsEnabled = enabled;
    [_firstAidPane_ setControlsEnabled:enabled];
    [_erasePane_ setControlsEnabled:enabled];
    [_partitionPane_ setControlsEnabled:enabled];
    [_restorePane_ setControlsEnabled:enabled];
    [_raidPane_ setControlsEnabled:enabled];
    [_volumesPane_ setControlsEnabled:enabled];
    [_snapshotsPane_ setControlsEnabled:enabled];
}

- (void)selectTabWithIdentifier:(NSString *)identifier
{
    if ([self.tabView indexOfTabViewItemWithIdentifier:identifier]
            != NSNotFound) {
        [self.tabView selectTabViewItemWithIdentifier:identifier];
    }
}

- (id)firstAidPane
{
    return _firstAidPane_;
}

- (id)erasePane
{
    return _erasePane_;
}

- (id)restorePane
{
    return _restorePane_;
}

- (id)snapshotsPane
{
    return _snapshotsPane_;
}

- (void)showRestorePaneWithSource:(DUStorageObject *)object
{
    [_restorePane_ setSourceObject:object];
    [self selectTabWithIdentifier:DUTabRestore];
}

#pragma mark - NSTabViewDelegate

// Disabled tabs (operation unavailable for the selection) cannot be
// selected, by click or programmatically.
- (BOOL)tabView:(NSTabView *)tabView
    shouldSelectTabViewItem:(NSTabViewItem *)item
{
    (void)tabView;
    return _forcingSelection || ![_disabledTabs containsObject:item.identifier];
}

// Tab swaps leave 1px-stale text in regions the backend does not damage
// (observed as double-struck labels in unrelated panes); one synchronous
// full-window redraw after each selection heals them.
- (void)tabView:(NSTabView *)tabView
    didSelectTabViewItem:(NSTabViewItem *)item
{
    (void)item;
    NSWindow *window = tabView.window;
    if (window != nil) {
        [[window contentView] setNeedsDisplay:YES];
        [window display];
    }
}

@end

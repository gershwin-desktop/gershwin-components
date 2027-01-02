/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUDeviceBrowserController.h"

#import "AppearanceMetrics.h"
#import "DUDeviceCell.h"
#import "DUDeviceOutlineView.h"
#import "DUDiskImage.h"
#import "DUIcons.h"
#import "DUOpticalMedia.h"
#import "DUPartition.h"
#import "DURAIDSet.h"
#import "DUStorageDevice.h"
#import "DUStorageManager.h"
#import "DUStorageObject.h"
#import "DUStorageVolume.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"

static NSString * const kColumnIdentifier = @"devices";
// What the toolkit leaves between a row's triangle and its content.
static const CGFloat kTriangleGap = 5.0;

@interface DUDeviceBrowserController ()
    <NSOutlineViewDataSource, NSOutlineViewDelegate>
@property (nonatomic, strong) DUStorageManager *storageManager;
@property (nonatomic, strong, readwrite) NSView *containerView;
@property (nonatomic, strong) NSScrollView *scrollView;
@property (nonatomic, strong) DUDeviceOutlineView *outlineView;

// Every object the outline can show, in display order.
@property (nonatomic, copy) NSArray<DUStorageObject *> *visibleObjects;
// The outline reads from this copy and not from the manager, whose snapshot
// is replaced on a worker thread between two questions of the data source.
@property (nonatomic, copy) NSArray<DUStorageObject *> *rootItems;
@end

// The protocol marks every method as required; those left out here would
// replace the column's own cell.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wprotocol"
@implementation DUDeviceBrowserController {
#pragma clang diagnostic pop
    // reloadData drops the selection for a moment; that transient "nothing
    // selected" must not reach the panes, or each one throws away its
    // pending edits on every device refresh.
    BOOL _reloading;
    // Mode the current rows were built for: a flat list says nothing about
    // which disks the user had expanded.
    BOOL _flatRows;
    NSMutableSet<NSString *> *_expandedIdentifiers;
    // Pools already shown; each is opened only when it first appears.
    NSMutableSet<NSString *> *_shownPools;
}

- (instancetype)initWithStorageManager:(DUStorageManager *)manager
{
    NSParameterAssert(manager != nil);
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _storageManager = manager;
    _visibleObjects = @[];
    _rootItems = @[];
    _expandedIdentifiers = [NSMutableSet set];
    _shownPools = [NSMutableSet set];

    _outlineView =
        [[DUDeviceOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 190, 300)];
    NSTableColumn *column =
        [[NSTableColumn alloc] initWithIdentifier:kColumnIdentifier];
    column.title = @"";
    column.resizingMask = NSTableColumnAutoresizingMask;
    column.width = 186.0;
    DUDeviceCell *cell = [[DUDeviceCell alloc] initTextCell:@""];
    cell.editable = NO;
    cell.font = METRICS_FONT_SYSTEM_REGULAR_11;
    cell.lineBreakMode = NSLineBreakByTruncatingMiddle;
    column.dataCell = cell;
    [_outlineView addTableColumn:column];
    _outlineView.outlineTableColumn = column;
    _outlineView.indentationPerLevel = 12.0;
    _outlineView.dataSource = self;
    _outlineView.delegate = self;
    _outlineView.autoresizesOutlineColumn = YES;
    [_outlineView setAction:@selector(outlineClicked:)];
    [_outlineView setTarget:self];
    // Accept file drops from Filer so image files can be added to the
    // list by dropping them onto the left pane.
    [_outlineView registerForDraggedTypes:@[ NSFilenamesPboardType,
                                             NSURLPboardType ]];

    _scrollView = [[NSScrollView alloc]
        initWithFrame:NSMakeRect(0, 0, 190, 300)];
    _scrollView.documentView = _outlineView;
    _scrollView.hasVerticalScroller = YES;
    // A short device list leaves no empty scroller track beside it.
    _scrollView.autohidesScrollers = YES;
    // The window sets the pane's width; the list follows it.
    _scrollView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

    _containerView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 190, 300)];
    // Fixed width pane per SPEC section 36; only height follows the window.
    _containerView.autoresizingMask = NSViewHeightSizable;
    _scrollView.frame = _containerView.bounds;
    [_containerView addSubview:_scrollView];
    return self;
}

#pragma mark - Reload

- (void)reloadWithPreferredSelection:(NSString *)preferredIdentifier
{
    // Preserve expansion + selection across topology refreshes. Every
    // level counts: a volume is only on screen while its partition is
    // expanded, and a rescan hands over new objects for all of them.
    if (!_flatRows) {
        for (DUStorageObject *object in self.visibleObjects) {
            if ([self.outlineView isItemExpanded:object]) {
                [_expandedIdentifiers addObject:object.identifier];
            } else {
                [_expandedIdentifiers removeObject:object.identifier];
            }
        }
    }
    NSString *selectedIdentifier = self.selectedObject.identifier;
    NSClipView *clip = self.scrollView.contentView;
    NSPoint scrolled = clip.bounds.origin;

    _reloading = YES;
    [self rebuildVisibleRows];

    [self.outlineView reloadData];
    // visibleObjects is in pre-order, so a parent is expanded before its
    // children are asked to.
    for (DUStorageObject *object in self.visibleObjects) {
        BOOL expand = [_expandedIdentifiers containsObject:object.identifier];
        if (object.type == DUStorageObjectTypePool &&
            object.children.count > 0 && !_flatRows &&
            ![_shownPools containsObject:object.identifier]) {
            [_shownPools addObject:object.identifier];
            expand = YES;
        }
        if (expand) {
            [self.outlineView expandItem:object];
        }
    }
    _reloading = NO;

    NSString *target = preferredIdentifier ?: selectedIdentifier;
    DUStorageObject *resolved = nil;
    if (target.length > 0) {
        resolved = [self storageObjectForVisibleIdentifier:target];
    }
    if (resolved == nil && self.visibleObjects.count > 0) {
        resolved = self.visibleObjects.firstObject;
    }
    if (resolved != nil) {
        // A selection the user could not see would still be the target of
        // every toolbar command, so reveal it rather than drop it.
        if (!_flatRows) {
            [self expandAncestorsOfObject:resolved];
        }
        // -rowForItem: answers -1, not NSNotFound, for an item without a row.
        NSInteger row = [self.outlineView rowForItem:resolved];
        if (row >= 0) {
            [self.outlineView selectRowIndexes:
                                  [NSIndexSet indexSetWithIndex:row]
                             byExtendingSelection:NO];
            // The list was empty for a moment, which scrolled it to the top;
            // a refresh in the background must not move it under the mouse.
            [clip scrollToPoint:[clip constrainScrollPoint:scrolled]];
            [self.scrollView reflectScrolledClipView:clip];
            if (preferredIdentifier != nil &&
                ![preferredIdentifier isEqualToString:selectedIdentifier]) {
                [self.outlineView scrollRowToVisible:row];
            }
            return;
        }
    }
    [self notifySelection:nil];
}

- (void)expandAncestorsOfObject:(DUStorageObject *)object
{
    NSMutableArray<DUStorageObject *> *ancestors = [NSMutableArray array];
    for (DUStorageObject *parent = object.parent; parent != nil;
         parent = parent.parent) {
        [ancestors insertObject:parent atIndex:0];
    }
    for (DUStorageObject *ancestor in ancestors) {
        [self.outlineView expandItem:ancestor];
    }
}

- (void)rebuildVisibleRows
{
    NSMutableArray<DUStorageObject *> *all = [NSMutableArray array];
    for (DUStorageObject *root in self.storageManager.currentObjects) {
        [all addObjectsFromArray:[root flattenObjects]];
    }
    _flatRows = self.showOnlyVolumes;
    if (_flatRows) {
        // View > Show Only Volumes: disks, pools and partitions are only
        // boxes around the volumes, so the volumes stand side by side.
        NSMutableArray<DUStorageObject *> *volumes = [NSMutableArray array];
        for (DUStorageObject *object in all) {
            if (object.type == DUStorageObjectTypeVolume) {
                [volumes addObject:object];
            }
        }
        self.rootItems = volumes;
        self.visibleObjects = volumes;
        return;
    }
    self.rootItems = self.storageManager.currentObjects;
    self.visibleObjects = all;
}

- (NSArray<DUStorageObject *> *)childrenOfItem:(id)item
{
    if (item == nil) {
        return self.rootItems;
    }
    return _flatRows ? @[] : [(DUStorageObject *)item children];
}

- (DUStorageObject *)storageObjectForVisibleIdentifier:(NSString *)identifier
{
    for (DUStorageObject *candidate in self.visibleObjects) {
        if ([candidate.identifier isEqualToString:identifier]) {
            return candidate;
        }
    }
    return nil;
}

- (DUStorageObject *)selectedObject
{
    NSInteger row = self.outlineView.selectedRow;
    if (row < 0)
      {
        return nil;
      }
    /* -itemAtRow: is the authoritative mapping from visual row to model
     * object; indexing visibleObjects by row number can diverge when
     * items are collapsed or expanded. */
    id item = [self.outlineView itemAtRow: row];
    if (![item isKindOfClass:[DUStorageObject class]])
      {
        return nil;
      }
    return item;
}

#pragma mark - User intent

- (void)outlineClicked:(id)sender
{
    (void)sender;
    [self notifySelection:self.selectedObject];
}

// Column clicks carry no sorting behavior here.
- (void)outlineView:(NSOutlineView *)outlineView
    didClickTableColumn:(NSTableColumn *)aTableColumn
{
    (void)outlineView;
    (void)aTableColumn;
}

// Row-view hooks: default row views are used unchanged.
- (NSTableRowView *)outlineView:(NSOutlineView *)outlineView
                rowViewForItem:(id)item
{
    (void)outlineView;
    (void)item;
    return nil;
}

- (void)outlineView:(NSOutlineView *)outlineView
       didAddRowView:(NSTableRowView *)rowView
              forRow:(NSInteger)rowIndex
{
    (void)outlineView;
    (void)rowView;
    (void)rowIndex;
}

- (void)outlineView:(NSOutlineView *)outlineView
    didRemoveRowView:(NSTableRowView *)rowView
              forRow:(NSInteger)rowIndex
{
    (void)outlineView;
    (void)rowView;
    (void)rowIndex;
}

// GNUstep declares every delegate callback as required; the ones without
// behavior stay as explicit no-ops so the protocol contract is visible.
- (BOOL)outlineView:(NSOutlineView *)outlineView
    shouldCollapseItem:(id)item
{
    (void)outlineView;
    (void)item;
    return YES;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView
     shouldEditTableColumn:(NSTableColumn *)tableColumn
                     item:(id)item
{
    (void)outlineView;
    (void)tableColumn;
    (void)item;
    return NO;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView
    shouldExpandItem:(id)item
{
    (void)outlineView;
    (void)item;
    return YES;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView
    shouldSelectItem:(id)item
{
    (void)outlineView;
    (void)item;
    return YES;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView
    shouldSelectTableColumn:(NSTableColumn *)tableColumn
{
    (void)outlineView;
    (void)tableColumn;
    return NO;
}

- (void)outlineView:(NSOutlineView *)outlineView
    willDisplayCell:(id)cell
     forTableColumn:(NSTableColumn *)tableColumn
               item:(id)item
{
    (void)tableColumn;
    DUDeviceCell *deviceCell = cell;
    [deviceCell setTextColor:[self titleColorForObject:item]];
    [deviceCell setIcon:[self iconForObject:item]];

    // The toolkit indents a row by the width of its triangle, and by a third
    // width where there is none, so rows of one level would not line up.
    CGFloat open = [[NSImage imageNamed:@"common_ArrowDownH"] size].width;
    CGFloat closed = [[NSImage imageNamed:@"common_ArrowRightH"] size].width;
    CGFloat widest = MAX(open, closed);
    if (![outlineView isExpandable:item]) {
        deviceCell.indentation = widest + kTriangleGap;
    } else {
        deviceCell.indentation =
            widest - ([outlineView isItemExpanded:item] ? open : closed);
    }
}

- (void)outlineView:(NSOutlineView *)outlineView
    willDisplayOutlineCell:(id)cell
            forTableColumn:(NSTableColumn *)tableColumn
                      item:(id)item
{
    (void)tableColumn;
    if (![outlineView isExpandable:item]) {
        // Without an image the row gets no indentation but that of its level.
        [(NSCell *)cell setImage:nil];
    }
}

- (CGFloat)outlineView:(NSOutlineView *)outlineView
        heightOfRowByItem:(id)item
{
    (void)outlineView;
    (void)item;
    return 20.0;
}

- (CGFloat)outlineView:(NSOutlineView *)outlineView
        sizeToFitWidthOfColumn:(NSInteger)columnIndex
{
    (void)outlineView;
    (void)columnIndex;
    return 0.0;
}

- (BOOL)selectionShouldChangeInOutlineView:(NSOutlineView *)outlineView
{
    (void)outlineView;
    return YES;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView
           shouldShowCellExpansionForTableColumn:(NSTableColumn *)tableColumn
                                            item:(id)item
{
    (void)outlineView;
    (void)tableColumn;
    (void)item;
    return NO;
}

- (NSString *)outlineView:(NSOutlineView *)outlineView
                   toolTipForCell:(NSCell *)cell
                     rect:(NSRectPointer)rect
              tableColumn:(NSTableColumn *)tableColumn
                     item:(id)item
            mouseLocation:(NSPoint)mouseLocation
{
    (void)outlineView;
    (void)cell;
    (void)rect;
    (void)tableColumn;
    (void)item;
    (void)mouseLocation;
    return nil;
}

- (void)outlineViewColumnDidMove:(NSNotification *)aNotification
{
    (void)aNotification;
}

- (void)outlineViewColumnDidResize:(NSNotification *)aNotification
{
    (void)aNotification;
}

- (void)outlineViewItemDidCollapse:(NSNotification *)aNotification
{
    (void)aNotification;
}

- (void)outlineViewItemDidExpand:(NSNotification *)aNotification
{
    (void)aNotification;
}

- (void)outlineViewItemWillCollapse:(NSNotification *)aNotification
{
    (void)aNotification;
}

- (void)outlineViewItemWillExpand:(NSNotification *)aNotification
{
    (void)aNotification;
}

- (void)outlineViewSelectionIsChanging:(NSNotification *)aNotification
{
    (void)aNotification;
}

- (void)outlineViewSelectionDidChange:(NSNotification *)notification
{
    (void)notification;
    if (_reloading) {
        return;
    }
    [self notifySelection:self.selectedObject];
}

- (void)notifySelection:(DUStorageObject *)object
{
    if ([self.delegate respondsToSelector:@selector(browserSelectionChanged:)]) {
        [self.delegate browserSelectionChanged:object];
    }
}

#pragma mark - Context menu (SPEC section 33)

- (NSMenu *)menuForEvent:(NSEvent *)event
{
    NSPoint point = [self.outlineView convertPoint:event.locationInWindow
                                          fromView:nil];
    NSInteger row = [self.outlineView rowAtPoint:point];
    if (row < 0) {
        return nil;
    }
    [self.outlineView selectRowIndexes:[NSIndexSet indexSetWithIndex:row]
                  byExtendingSelection:NO];

    DUStorageObject *object = [self.outlineView itemAtRow:row];
    DUStorageCapabilities *caps = object.capabilities;

    NSMenu *menu = [[NSMenu alloc] init];
    void (^add)(NSString *, NSString *) =
        ^(NSString *title, NSString *token) {
            NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title
                                                          action:nil
                                                   keyEquivalent:@""];
            item.representedObject = token;
            item.target = self;
            item.action = @selector(contextCommand:);
            [menu addItem:item];
        };

    add(NSLocalizedString(@"Get Information", nil), @"info");
    if (caps.canVerify) {
        add(NSLocalizedString(@"Verify", nil), @"verify");
    }
    if (caps.canRepair) {
        add(NSLocalizedString(@"Repair", nil), @"repair");
    }
    if (caps.canMount) {
        add(NSLocalizedString(@"Mount", nil), @"mount");
    }
    if (caps.canUnmount) {
        add(NSLocalizedString(@"Unmount", nil), @"unmount");
    }
    if ([object isKindOfClass:[DUZFSVolume class]]) {
        DUZFSVolume *volume = (DUZFSVolume *)object;
        add(NSLocalizedString(@"Take Snapshot...", nil), @"snapshot");
        if (volume.locked && volume.usesPassword) {
            add(NSLocalizedString(@"Unlock...", nil), @"unlock");
        } else if (volume.encrypted && !volume.locked &&
                   !volume.systemVolume) {
            add(NSLocalizedString(@"Lock", nil), @"lock");
        }
    }
    if (caps.canErase) {
        add(NSLocalizedString(@"Erase", nil), @"erase");
    }
    if (caps.canBurn) {
        add(NSLocalizedString(@"Burn", nil), @"burn");
    }
    if (caps.canEject) {
        add(NSLocalizedString(@"Eject", nil), @"eject");
    }
    return menu;
}

- (void)contextCommand:(NSMenuItem *)sender
{
    DUStorageObject *object = self.selectedObject;
    if (object != nil) {
        [self.delegate browserRequestCommand:sender.representedObject
                                   forObject:object];
    }
}

#pragma mark - NSOutlineView data source

- (NSInteger)outlineView:(NSOutlineView *)outlineView
              numberOfChildrenOfItem:(id)item
{
    (void)outlineView;
    return [self childrenOfItem:item].count;
}

- (id)outlineView:(NSOutlineView *)outlineView
             child:(NSInteger)index
            ofItem:(id)item
{
    (void)outlineView;
    return [self childrenOfItem:item][index];
}

// GNUstep declares these as required protocol members even though this
// browser is entirely view-based; provide honest minimal implementations.
- (id)outlineView:(NSOutlineView *)outlineView
    objectValueForTableColumn:(NSTableColumn *)tableColumn
                       byItem:(id)item
{
    (void)outlineView;
    (void)tableColumn;
    return [self titleForObject:item];
}

// Editing is not offered in the browser; refuse writes.
- (void)outlineView:(NSOutlineView *)outlineView
     setObjectValue:(id)object
      forTableColumn:(NSTableColumn *)tableColumn
               byItem:(id)item
{
    (void)outlineView;
    (void)object;
    (void)tableColumn;
    (void)item;
}

- (id)outlineView:(NSOutlineView *)outlineView
      itemForPersistentObject:(id)persistentObject
{
    (void)outlineView;
    return [self storageObjectForVisibleIdentifier:persistentObject];
}

- (id)outlineView:(NSOutlineView *)outlineView
    persistentObjectForItem:(id)item
{
    (void)outlineView;
    return [(DUStorageObject *)item identifier];
}

// The tree is always presented in discovery order; sorting is refused.
- (void)outlineView:(NSOutlineView *)outlineView
    sortDescriptorsDidChange:(NSArray *)sortDescriptors
{
    (void)outlineView;
    (void)sortDescriptors;
}

// Promised-file drag destinations are not offered by this browser.
- (NSArray *)outlineView:(NSOutlineView *)outlineView
namesOfPromisedFilesDroppedAtDestination:(NSURL *)dropDestination
          forDraggedItems:(NSArray *)items
{
    (void)outlineView;
    (void)dropDestination;
    (void)items;
    return nil;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView
         writeItems:(NSArray *)items
        toPasteboard:(NSPasteboard *)pasteboard
{
    // Drag sources are not offered; nothing is ever written.
    (void)outlineView;
    (void)items;
    (void)pasteboard;
    return NO;
}

- (NSDragOperation)outlineView:(NSOutlineView *)outlineView
                   validateDrop:(id<NSDraggingInfo>)info
                    proposedItem:(id)item
              proposedChildIndex:(NSInteger)index
{
    (void)outlineView;
    (void)item;
    (void)index;
    // Only file drops that contain at least one disk-image file are accepted;
    // everything else is refused so the pane does not advertise a drop it
    // cannot honor.
    NSArray<NSURL *> *urls =
        [self imageFileURLsFromPasteboard:[info draggingPasteboard]];
    return urls.count > 0 ? NSDragOperationCopy : NSDragOperationNone;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView
            acceptDrop:(id<NSDraggingInfo>)info
                  item:(id)item
              childIndex:(NSInteger)index
{
    (void)outlineView;
    (void)item;
    (void)index;
    NSArray<NSURL *> *urls =
        [self imageFileURLsFromPasteboard:[info draggingPasteboard]];
    if (urls.count == 0) {
        return NO;
    }
    if ([self.delegate
            respondsToSelector:@selector(browserDidDropImageFiles:)]) {
        [self.delegate browserDidDropImageFiles:urls];
    }
    return YES;
}

#pragma mark - Image-file drop helpers

+ (NSSet<NSString *> *)diskImagePathExtensions
{
    // Extensions we treat as mountable disk images.  Kept broad so the common
    // raw and virtualization formats are accepted when dropped from Filer.
    static NSSet<NSString *> *extensions = nil;
    if (extensions == nil) {
        extensions = [NSSet
            setWithObjects:@"img", @"dmg", @"iso", @"raw", @"qcow",
                           @"qcow2", @"vdi", @"vmdk", @"vhd", @"vhdx",
                           @"hdd", @"cdr", @"toast", @"sparseimage", @"bin",
                           @"cue", @"nrg", nil];
    }
    return extensions;
}

- (NSArray<NSURL *> *)imageFileURLsFromPasteboard:(NSPasteboard *)pasteboard
{
    NSMutableArray<NSURL *> *urls = [NSMutableArray array];
    // A drag from Filer carries absolute paths under
    // NSFilenamesPboardType (and sometimes NSURLPboardType); read whichever
    // is present.
    NSArray *entries = [pasteboard propertyListForType:NSFilenamesPboardType];
    if (entries == nil) {
        entries = [pasteboard propertyListForType:NSURLPboardType];
    }
    for (id entry in entries) {
        NSURL *url = nil;
        if ([entry isKindOfClass:[NSString class]]) {
            if ([(NSString *)entry rangeOfString:@"://"].location !=
                NSNotFound) {
                url = [NSURL URLWithString:entry];
            } else {
                url = [NSURL fileURLWithPath:entry];
            }
        } else if ([entry isKindOfClass:[NSURL class]]) {
            url = entry;
        }
        if (url == nil || ![url isFileURL]) {
            continue;
        }
        NSString *ext = [[url pathExtension] lowercaseString];
        if ([[[self class] diskImagePathExtensions] containsObject:ext]) {
            [urls addObject:url];
        }
    }
    return urls;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView
       isItemExpandable:(id)item
{
    (void)outlineView;
    return [self childrenOfItem:item].count > 0;
}

#pragma mark - NSOutlineView delegate

- (NSString *)titleForObject:(DUStorageObject *)object
{
    NSString *name = object.displayName ?: @"";
    if ([object isKindOfClass:[DUZFSVolume class]] &&
        ((DUZFSVolume *)object).locked) {
        return [NSString
            stringWithFormat:NSLocalizedString(@"%@ (Locked)", nil), name];
    }
    return name;
}

// Gray for what is not mounted, as the disk tools of old did; red for a pool
// that needs the user's attention.
- (NSColor *)titleColorForObject:(DUStorageObject *)object
{
    BOOL partOfPool = object.type == DUStorageObjectTypePartition &&
        object.pool != nil;
    if (partOfPool || [object isKindOfClass:[DUZFSPool class]]) {
        DUZFSPool *pool = [DUZFSPool poolBehindObject:object];
        if (!pool.imported) {
            return [NSColor disabledControlTextColor];
        }
        if (pool.health != DUZFSHealthOnline &&
            pool.health != DUZFSHealthUnknown) {
            return [NSColor redColor];
        }
    } else if ([object isKindOfClass:[DUStorageVolume class]] &&
               !((DUStorageVolume *)object).mounted) {
        // A virtual disk is never mounted, it is used like a disk.
        BOOL virtualDisk = [object isKindOfClass:[DUZFSVolume class]] &&
            ((DUZFSVolume *)object).virtualDisk;
        if (!virtualDisk) {
            return [NSColor disabledControlTextColor];
        }
    }
    return [NSColor controlTextColor];
}

- (NSImage *)iconForObject:(DUStorageObject *)object
{
    NSString *name = nil;
    switch (object.type) {
        case DUStorageObjectTypeDevice: {
            name = @"disk";
            break;
        }
        case DUStorageObjectTypePartition:
        case DUStorageObjectTypeVolume: {
            BOOL virtualDisk = [object isKindOfClass:[DUZFSVolume class]] &&
                ((DUZFSVolume *)object).virtualDisk;
            name = virtualDisk ? @"disk" : @"volume";
            break;
        }
        case DUStorageObjectTypeOpticalMedia: {
            name = @"media";
            break;
        }
        case DUStorageObjectTypeDiskImage: {
            name = @"image";
            break;
        }
        case DUStorageObjectTypeRAIDSet:
        case DUStorageObjectTypePool: {
            name = @"raid";
            break;
        }
    }
    if (name == nil) {
        return nil;
    }
    return [DUIcons iconNamed:name];
}

@end

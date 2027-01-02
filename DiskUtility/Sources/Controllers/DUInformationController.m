/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUInformationController.h"

#import "DUFiler.h"

#import "AppearanceMetrics.h"
#import "DUDiskImage.h"
#import "DUFirstAidViewController.h"
#import "DUIcons.h"
#import "DUOpticalMedia.h"
#import "DUPartition.h"
#import "DUPartitionTableParser.h"
#import "DUPartitionTypeNames.h"
#import "DUParsing.h"
#import "DUStorageDevice.h"
#import "DUStorageObject.h"
#import "DUStorageVolume.h"
#import "DUZFSPool.h"
#import "DUZFSVolume.h"

// Unknown-value placeholder per ARCHITECTURE.md section 13.
static NSString * const kUnknownValue = @"-";

// The info grid is re-rendered in place on every selection/topology
// update. Without an opaque background each render would draw its labels
// over the pixels of the previous one, so text would accumulate into a
// smudged, ever-bolder mess.
@interface DUInfoAreaView : NSView
@end

@implementation DUInfoAreaView

- (void)drawRect:(NSRect)dirtyRect
{
    [super drawRect:dirtyRect];
}

@end

@interface DUInfoTextField : NSTextField
@end

@implementation DUInfoTextField
@end

// The place a volume is mounted at; a click opens it in Filer.
@interface DUInfoPathLink : DUInfoTextField
@property (nonatomic, copy) NSString *path;
@end

@implementation DUInfoPathLink

- (void)resetCursorRects
{
    [self addCursorRect:self.bounds cursor:[NSCursor pointingHandCursor]];
}

// The first click already opens, also while another window is in front.
- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    (void)event;
    return YES;
}

- (void)mouseDown:(NSEvent *)event
{
    NSEvent *up = [self.window
        nextEventMatchingMask:NSLeftMouseUpMask];
    NSPoint point = [self convertPoint:up.locationInWindow fromView:nil];
    (void)event;
    if (NSPointInRect(point, self.bounds)) {
        [self sendAction:self.action to:self.target];
    }
}

@end

@interface DUInformationController ()
@property (nonatomic, strong, readwrite) NSView *view;
@property (nonatomic, strong) NSImageView *iconView;
@property (nonatomic, strong) NSMutableArray<NSView *> *fieldViews;
@end

@implementation DUInformationController

- (instancetype)init
{
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _fieldViews = [NSMutableArray array];
    // Height matches kInfoPanelHeight in DUMainWindowController: tall enough
    // for the widest row set (5 rows of 18pt in two columns) plus the type
    // icon band and the margins. The window controller owns the real frame.
    _view = [[DUInfoAreaView alloc] initWithFrame:NSMakeRect(0, 0, 700, 140)];
    _view.autoresizingMask =
        NSViewWidthSizable | NSViewHeightSizable;
    return self;
}

#pragma mark - Presentation

- (void)setObject:(DUStorageObject *)object
{
    // Erase the whole area, including the frames of the subviews we are
    // about to remove: their old pixels must not survive the re-render.
    [_view setNeedsDisplay:YES];
    for (NSView *subview in _view.subviews) {
        [subview removeFromSuperview];
    }
    [_fieldViews removeAllObjects];
    if (object == nil) {
        return;
    }

    NSMutableArray<NSArray<NSString *> *> *rows = [NSMutableArray array];
    NSString *iconName = @"disk";

    switch (object.type) {
        case DUStorageObjectTypeDevice: {
            DUStorageDevice *device = (DUStorageDevice *)object;
            if (device.optical) {
                iconName = @"optical";
                DUOpticalMedia *media = (DUOpticalMedia *)device.children.firstObject;
                [self addOpticalRows:media device:device into:rows];
            } else {
                iconName = @"disk";
                [rows addObject:@[
                    NSLocalizedString(@"Device:", nil),
                    object.displayName ?: kUnknownValue
                ]];
                [rows addObject:@[
                    NSLocalizedString(@"Connection:", nil),
                    device.connectionType ?: kUnknownValue
                ]];
                [rows addObject:@[
                    NSLocalizedString(@"Connection Type:", nil),
                    device.connectionIsInternal
                        ? NSLocalizedString(@"Internal", nil)
                        : NSLocalizedString(@"External", nil)
                ]];
                [rows addObject:@[
                    NSLocalizedString(@"Capacity:", nil),
                    [DUParsing humanReadableSizeFromBytes:
                                     device.capacityBytes]
                ]];
                [rows addObject:@[
                    NSLocalizedString(@"Partition Map Scheme:", nil),
                    // A table the backend could not read is not the same
                    // as no table; "None" would be a false statement.
                    device.partitionTableUnreadable
                        ? kUnknownValue
                        : [DUPartitionTypeNames
                              schemeDisplayName:device.partitionScheme]
                ]];
                [rows addObject:@[
                    NSLocalizedString(@"Read Status:", nil),
                    NSLocalizedString(@"Supported", nil)
                ]];
                [rows addObject:@[
                    NSLocalizedString(@"Write Status:", nil),
                    device.readOnly
                        ? NSLocalizedString(@"Read-only", nil)
                        : NSLocalizedString(@"Supported", nil)
                ]];
                [rows addObject:@[
                    NSLocalizedString(@"Health Status:", nil),
                    device.healthStatus ?: kUnknownValue
                ]];
                [rows addObject:@[
                    NSLocalizedString(@"SMART Status:", nil),
                    [DUStorageDevice localizedSmartStatus:device.smartStatus]
                ]];
                if (device.mediumUnchecked) {
                    [rows addObject:@[
                        NSLocalizedString(@"Status:", nil),
                        NSLocalizedString(@"Empty or ejected, click Mount to "
                                          @"find out", nil)
                    ]];
                }
                for (DUStorageObject *row in [device flattenObjects]) {
                    if (row.pool != nil) {
                        [rows addObject:@[
                            NSLocalizedString(@"Pool:", nil),
                            row.pool.imported ? row.pool.poolName
                                : [NSString stringWithFormat:
                                      NSLocalizedString(@"%@ (Ejected)", nil),
                                      row.pool.poolName]
                        ]];
                    }
                }
            }
            break;
        }
        case DUStorageObjectTypeVolume:
        case DUStorageObjectTypePartition: {
            if ([object isKindOfClass:[DUZFSVolume class]]) {
                DUZFSVolume *zfsVolume = (DUZFSVolume *)object;
                iconName = zfsVolume.virtualDisk ? @"disk" : @"volume";
                [self addZFSVolumeRows:zfsVolume into:rows];
                break;
            }
            iconName = @"volume";
            DUStorageVolume *volume = nil;
            DUPartition *partition = nil;
            if ([object isKindOfClass:[DUStorageVolume class]]) {
                volume = (DUStorageVolume *)object;
                if ([volume.parent isKindOfClass:[DUPartition class]]) {
                    partition = (DUPartition *)volume.parent;
                }
            } else {
                partition = (DUPartition *)object;
                volume = partition.volume;
            }
            if (partition.pool != nil && object.type == DUStorageObjectTypePartition) {
                [rows addObject:@[
                    NSLocalizedString(@"Filesystem:", nil),
                    NSLocalizedString(@"ZFS", nil)
                ]];
                [self addPoolRows:partition.pool into:rows];
                [self addPartitionRows:partition into:rows];
                break;
            }
            if (volume == nil) {
                [rows addObject:@[
                    NSLocalizedString(@"Filesystem:", nil), kUnknownValue
                ]];
                [self addPartitionRows:partition into:rows];
                break;
            }
            [rows addObject:@[
                NSLocalizedString(@"Mount Point:", nil),
                volume.mountPoint ?: NSLocalizedString(
                                          @"Not mounted", nil)
            ]];
            [rows addObject:@[
                NSLocalizedString(@"Filesystem:", nil),
                [DUPartitionTableParser filesystemDisplayName:
                    volume.filesystemVariant ?: volume.filesystemType]
            ]];
            [rows addObject:@[
                NSLocalizedString(@"Ownership:", nil),
                volume.ownersEnabled
                    ? NSLocalizedString(@"Enabled", nil)
                    : NSLocalizedString(@"Disabled", nil)
            ]];
            [rows addObject:@[
                NSLocalizedString(@"Capacity:", nil),
                [DUParsing humanReadableSizeFromBytes:
                                 volume.capacityBytes]
            ]];
            [rows addObject:@[
                NSLocalizedString(@"Available:", nil),
                volume.availableBytes != 0
                    ? [DUParsing humanReadableSizeFromBytes:
                                       volume.availableBytes]
                    : kUnknownValue
            ]];
            [rows addObject:@[
                NSLocalizedString(@"Used:", nil),
                volume.usedBytes != 0
                    ? [DUParsing humanReadableSizeFromBytes:
                                       volume.usedBytes]
                    : kUnknownValue
            ]];
            // Few file systems can tell these without reading every folder.
            if (volume.fileCount != NSNotFound && volume.fileCount > 0) {
                [rows addObject:@[
                    NSLocalizedString(@"Files:", nil),
                    [NSString stringWithFormat:@"%lu",
                        (unsigned long)volume.fileCount]
                ]];
            }
            if (volume.folderCount != NSNotFound && volume.folderCount > 0) {
                [rows addObject:@[
                    NSLocalizedString(@"Folders:", nil),
                    [NSString stringWithFormat:@"%lu",
                        (unsigned long)volume.folderCount]
                ]];
            }
            [self addPartitionRows:partition into:rows];
            break;
        }
        case DUStorageObjectTypeOpticalMedia: {
            iconName = @"media";
            DUOpticalMedia *media = (DUOpticalMedia *)object;
            [self addOpticalRows:media device:nil into:rows];
            break;
        }
        case DUStorageObjectTypeDiskImage: {
            iconName = @"image";
            DUDiskImage *image = (DUDiskImage *)object;
            [rows addObject:@[
                NSLocalizedString(@"Image File:", nil),
                image.path ?: kUnknownValue
            ]];
            [rows addObject:@[
                NSLocalizedString(@"Format:", nil),
                image.format ?: kUnknownValue
            ]];
            [rows addObject:@[
                NSLocalizedString(@"Size:", nil),
                [DUParsing humanReadableSizeFromBytes:image.sizeBytes]
            ]];
            [rows addObject:@[
                NSLocalizedString(@"Compressed:", nil),
                image.compressed ? NSLocalizedString(@"Yes", nil)
                                 : NSLocalizedString(@"No", nil)
            ]];
            [rows addObject:@[
                NSLocalizedString(@"Encrypted:", nil),
                image.encrypted ? NSLocalizedString(@"Yes", nil)
                                : NSLocalizedString(@"No", nil)
            ]];
            [rows addObject:@[
                NSLocalizedString(@"Mounted:", nil),
                image.mounted ? NSLocalizedString(@"Yes", nil)
                              : NSLocalizedString(@"No", nil)
            ]];
            break;
        }
        case DUStorageObjectTypePool: {
            iconName = @"raid";
            [self addPoolRows:(DUZFSPool *)object into:rows];
            break;
        }
        case DUStorageObjectTypeRAIDSet: {
            iconName = @"raid";
            [rows addObject:@[
                NSLocalizedString(@"Device:", nil),
                object.displayName ?: kUnknownValue
            ]];
            break;
        }
    }

    [self renderRows:rows iconName:iconName];
}

- (void)addPoolRows:(DUZFSPool *)pool
               into:(NSMutableArray<NSArray<NSString *> *> *)rows
{
    NSUInteger disks = 0;
    for (DUZFSDisk *disk in [pool flattenedDisks]) {
        if (![disk isGroup]) {
            disks++;
        }
    }
    [rows addObject:@[ NSLocalizedString(@"Pool:", nil),
                       pool.poolName ?: kUnknownValue ]];
    [rows addObject:@[ NSLocalizedString(@"Type:", nil),
                       [pool localizedLayout] ]];
    [rows addObject:@[ NSLocalizedString(@"Disks:", nil),
                       [NSString stringWithFormat:@"%lu",
                                                 (unsigned long)disks] ]];
    // An ejected pool was not opened, so its space is not known.
    if (pool.imported) {
        [rows addObject:@[ NSLocalizedString(@"Capacity:", nil),
                           [self sizeText:pool.capacityBytes] ]];
        [rows addObject:@[ NSLocalizedString(@"Available:", nil),
                           [self sizeText:pool.availableBytes] ]];
        [rows addObject:@[ NSLocalizedString(@"Used:", nil),
                           [self sizeText:pool.usedBytes] ]];
    } else {
        [rows addObject:@[ NSLocalizedString(@"Status:", nil),
                           NSLocalizedString(@"Ejected, click Mount to use it",
                                             nil) ]];
        return;
    }
    [rows addObject:@[ NSLocalizedString(@"Health Status:", nil),
                       [pool localizedHealth], pool.statusText ?: @"" ]];
    if (pool.imported) {
        [rows addObject:@[ NSLocalizedString(@"Last Verified:", nil),
                           [self lastVerifiedOfPool:pool] ]];
    }
    NSArray<NSString *> *advice = [pool adviceAtDate:[NSDate date]];
    if (advice.count > 0) {
        [rows addObject:@[ NSLocalizedString(@"Advice:", nil),
                           advice.firstObject,
                           [advice componentsJoinedByString:@"\n"] ]];
    }
}

- (NSString *)lastVerifiedOfPool:(DUZFSPool *)pool
{
    DUZFSScan *scan = pool.scan;
    if (scan.running) {
        return [NSString stringWithFormat:
            scan.rebuilding ? NSLocalizedString(@"Rebuilding, %d %%", nil)
                            : NSLocalizedString(@"Checking, %d %%", nil),
            (int)(scan.fraction * 100.0)];
    }
    // A finished rebuild is not a check of all the data.
    if (scan.finished == nil || scan.rebuilding || scan.canceled) {
        return NSLocalizedString(@"Never", nil);
    }
    return [DUFirstAidViewController dateTextOfScan:scan];
}

- (void)addZFSVolumeRows:(DUZFSVolume *)volume
                    into:(NSMutableArray<NSArray<NSString *> *> *)rows
{
    if (volume.virtualDisk) {
        [rows addObject:@[ NSLocalizedString(@"Device:", nil),
                           volume.backendPath ?: kUnknownValue ]];
    } else {
        [rows addObject:@[
            NSLocalizedString(@"Mount Point:", nil),
            volume.mountPoint ?: NSLocalizedString(@"Not mounted", nil)
        ]];
    }
    [rows addObject:@[
        NSLocalizedString(@"Format:", nil),
        volume.encrypted ? NSLocalizedString(@"ZFS (Encrypted)", nil)
                         : @"ZFS"
    ]];
    [rows addObject:@[ NSLocalizedString(@"Capacity:", nil),
                       [self sizeText:volume.capacityBytes] ]];
    [rows addObject:@[ NSLocalizedString(@"Available:", nil),
                       [self sizeText:volume.availableBytes] ]];
    [rows addObject:@[ NSLocalizedString(@"Used:", nil),
                       [self sizeText:volume.usedBytes] ]];
    [rows addObject:@[ NSLocalizedString(@"Snapshots:", nil),
                       [self sizeText:volume.snapshotBytes] ]];
    NSString *none = NSLocalizedString(@"None", nil);
    [rows addObject:@[
        NSLocalizedString(@"Quota:", nil),
        volume.quotaBytes > 0 ? [self sizeText:volume.quotaBytes] : none
    ]];
    [rows addObject:@[
        NSLocalizedString(@"Reserve:", nil),
        volume.reserveBytes > 0 ? [self sizeText:volume.reserveBytes] : none
    ]];
    [rows addObject:@[
        NSLocalizedString(@"Compression:", nil),
        volume.compressed
            ? [NSString stringWithFormat:NSLocalizedString(@"%.2f to 1", nil),
                                         volume.compressionRatio]
            : NSLocalizedString(@"Off", nil)
    ]];
    NSString *lock = volume.locked ? NSLocalizedString(@"Locked", nil)
                                   : NSLocalizedString(@"Unlocked", nil);
    if (volume.encrypted) {
        [rows addObject:@[ NSLocalizedString(@"Status:", nil), lock ]];
    }
    if (volume.origin.length > 0) {
        [rows addObject:@[ NSLocalizedString(@"Copied from:", nil),
                           volume.origin, volume.origin ]];
    }
    // The panel has room for ten rows; the lock state can share the format's.
    if (rows.count > 10 && volume.encrypted) {
        rows[1] = @[ NSLocalizedString(@"Format:", nil),
                     [NSString stringWithFormat:
                         NSLocalizedString(@"ZFS (Encrypted), %@", nil), lock] ];
        [rows removeObjectAtIndex:rows.count - 2];
    }
}

- (NSString *)sizeText:(unsigned long long)bytes
{
    return [DUParsing humanReadableSizeFromBytes:bytes];
}

- (void)addOpticalRows:(DUOpticalMedia *)media
                 device:(DUStorageDevice *)device
                   into:(NSMutableArray<NSArray<NSString *> *> *)rows
{
    if (device != nil) {
        [rows addObject:@[
            NSLocalizedString(@"Device:", nil),
            device.displayName ?: kUnknownValue
        ]];
    }
    if (media == nil) {
        [rows addObject:@[
            NSLocalizedString(@"Media:", nil),
            NSLocalizedString(@"No media present", nil)
        ]];
        return;
    }
    [rows addObject:@[
        NSLocalizedString(@"Media:", nil), media.displayName ?: kUnknownValue
    ]];
    [rows addObject:@[
        NSLocalizedString(@"Filesystem:", nil),
        media.filesystemType ?: kUnknownValue
    ]];
    [rows addObject:@[
        NSLocalizedString(@"Capacity:", nil),
        [DUParsing humanReadableSizeFromBytes:media.capacityBytes]
    ]];
    [rows addObject:@[
        NSLocalizedString(@"Used:", nil),
        [DUParsing humanReadableSizeFromBytes:media.usedBytes]
    ]];
    [rows addObject:@[
        NSLocalizedString(@"Free:", nil),
        [DUParsing humanReadableSizeFromBytes:media.freeBytes]
    ]];
    [rows addObject:@[
        NSLocalizedString(@"Writable:", nil),
        media.writable ? NSLocalizedString(@"Yes", nil)
                       : NSLocalizedString(@"No", nil)
    ]];
    [rows addObject:@[
        NSLocalizedString(@"Ejectable:", nil),
        media.ejectable ? NSLocalizedString(@"Yes", nil)
                        : NSLocalizedString(@"No", nil)
    ]];
}

// Two-column grid flowing left to right, wrapping into a second column of
// label/value pairs when the first fills up (SPEC section 22 example).
// The type icon sits in its own band above the grid so no row ever has to
// indent around it.
- (void)renderRows:(NSArray<NSArray<NSString *> *> *)rows
           iconName:(NSString *)iconName
{
    CGFloat width = NSWidth(_view.frame);
    CGFloat height = NSHeight(_view.frame);
    CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat rowHeight = METRICS_RADIO_BUTTON_SMALL_LINE_SPACING;
    CGFloat topMargin = METRICS_CONTENT_TOP_MARGIN;

    // Icon band consumes one row of vertical space.
    CGFloat gridTop = height - topMargin - 16.0 - METRICS_SPACE_8;

    // Wide footers flow two columns; the standalone information window is
    // narrow enough that two columns would truncate every value.
    NSInteger columnCount = width >= 520 ? 2 : 1;
    CGFloat gap = (columnCount == 2) ? METRICS_SPACE_24 : 0.0;
    CGFloat columnWidth =
        (width - 2 * side - gap * (columnCount - 1)) /
            (CGFloat)columnCount;

    NSInteger totalRows = (NSInteger)rows.count;
    NSInteger heightCapacity =
        (NSInteger)(floor((gridTop - METRICS_CONTENT_BOTTOM_MARGIN) /
                          rowHeight));
    if (heightCapacity < 1) {
        heightCapacity = 1;
    }
    /* More rows than one column can hold MUST flow into a second column
     * rather than growing downwards. The old code squeezed rowsPerColumn up
     * until they fitted, which put the last row at a negative y and cut it
     * off against the bottom of the window: a disk's "Partition Map Scheme" row
     * was permanently half invisible, and the rows a user most wants (the
     * capacity, the scheme, the health) are the ones at the end. */
    if (columnCount == 1 && totalRows > heightCapacity) {
        columnCount = 2;
        gap = METRICS_SPACE_24;
        columnWidth =
            (width - 2 * side - gap) / (CGFloat)columnCount;
    }
    // Two columns balance rows evenly; a single column simply fills down.
    NSInteger rowsPerColumn = (columnCount == 2)
        ? MIN(heightCapacity,
              (totalRows + 1) / 2)
        : heightCapacity;
    // Every row must fit into the columns we actually have: a grid taller
    // than heightCapacity squeezes toward the bottom margin instead of
    // spilling into a column that would sit outside the window.
    if (rowsPerColumn * columnCount < totalRows) {
        rowsPerColumn = (totalRows + columnCount - 1) / columnCount;
    }

    NSImage *icon = [DUIcons iconNamed:iconName];
    if (icon != nil) {
        NSImageView *imageView =
            [[NSImageView alloc] initWithFrame:NSMakeRect(
                                    side, height - topMargin - 16,
                                    16, 16)];
        imageView.image = icon;
        imageView.imageScaling = NSImageScaleProportionallyDown;
        [_view addSubview:imageView];
    }

    // Labels are right-aligned against their values, so each column's
    // label width is that of its longest label, capped to leave the value
    // most of the column.
    NSDictionary *labelAttributes =
        @{ NSFontAttributeName : METRICS_FONT_SYSTEM_BOLD_11 };
    CGFloat labelInset = 4.0;
    CGFloat labelWidths[columnCount];
    for (NSInteger column = 0; column < columnCount; column++) {
        labelWidths[column] = 0.0;
    }
    for (NSUInteger index = 0; index < rows.count; index++) {
        NSUInteger columnIndex = index / (NSUInteger)rowsPerColumn;
        CGFloat needed = ceil([rows[index][0] sizeWithAttributes:labelAttributes].width) +
            labelInset;
        labelWidths[columnIndex] = MAX(labelWidths[columnIndex],
                                       MIN(needed, floor(columnWidth * 0.5)));
    }

    for (NSUInteger index = 0; index < rows.count; index++) {
        NSUInteger columnIndex = index / (NSUInteger)rowsPerColumn;
        NSUInteger rowIndex = index % (NSUInteger)rowsPerColumn;
        CGFloat x = side + columnIndex * (columnWidth + gap);
        CGFloat y =
            gridTop - (CGFloat)(rowIndex + 1) * rowHeight;
        CGFloat labelWidth = labelWidths[columnIndex];

        NSArray<NSString *> *pair = rows[index];
        NSTextField *label = [self textLabel:pair[0] bold:YES];
        label.alignment = NSRightTextAlignment;
        label.frame = NSMakeRect(x, y, labelWidth, rowHeight);
        [_view addSubview:label];

        NSTextField *value = [pair[0] isEqualToString:
                NSLocalizedString(@"Mount Point:", nil)] &&
            pair[1].isAbsolutePath
            ? [self linkToPath:pair[1]] : [self textLabel:pair[1] bold:NO];
        CGFloat valueX = x + labelWidth + METRICS_SPACE_8 - labelInset;
        value.frame =
            NSMakeRect(valueX, y, x + columnWidth - valueX, rowHeight);
        value.toolTip = pair.count > 2 && pair[2].length > 0 ? pair[2] : nil;
        if ([value isKindOfClass:[DUInfoPathLink class]]) {
            // Only the text is the link, not the empty space after it.
            NSRect frame = value.frame;
            frame.size.width = MIN(NSWidth(frame),
                                   ceil([(NSCell *)value.cell cellSize].width));
            value.frame = frame;
        }
        [_view addSubview:value];
    }
}

// Table-level facts about a partition; a row whose value the table does not
// carry is left out rather than shown as unknown.
- (void)addPartitionRows:(DUPartition *)partition
                    into:(NSMutableArray<NSArray<NSString *> *> *)rows
{
    NSString *type =
        [DUPartitionTypeNames typeDisplayForCode:partition.tableTypeCode];
    if (type != nil) {
        [rows addObject:@[ NSLocalizedString(@"Partition Type:", nil), type ]];
    }
    if (partition.partitionUUID.length > 0) {
        [rows addObject:@[
            NSLocalizedString(@"Partition UUID:", nil),
            partition.partitionUUID
        ]];
    }
    if (partition.name.length > 0) {
        [rows addObject:@[
            NSLocalizedString(@"Partition Label:", nil), partition.name
        ]];
    }
}

- (NSTextField *)linkToPath:(NSString *)path
{
    DUInfoPathLink *link = [[DUInfoPathLink alloc] initWithFrame:NSZeroRect];
    [self styleLabel:link text:path bold:NO];
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    style.lineBreakMode = NSLineBreakByTruncatingMiddle;
    link.attributedStringValue = [[NSAttributedString alloc]
        initWithString:path
            attributes:@{
                NSFontAttributeName : link.font,
                NSForegroundColorAttributeName : [NSColor blueColor],
                NSUnderlineStyleAttributeName : @(NSUnderlineStyleSingle),
                NSParagraphStyleAttributeName : style,
            }];
    link.path = path;
    // A click would start a selection, and that shows the text unstyled.
    link.selectable = NO;
    link.target = self;
    link.action = @selector(openPath:);
    return link;
}

- (void)openPath:(DUInfoPathLink *)link
{
    NSError *error = nil;
    if (![DUFiler openFolder:link.path error:&error]) {
        NSRunAlertPanel(NSLocalizedString(@"Disk Utility", nil), @"%@",
                        NSLocalizedString(@"OK", nil), nil, nil,
                        error.localizedDescription);
    }
}

- (NSTextField *)textLabel:(NSString *)text bold:(BOOL)bold
{
    NSTextField *label = [[DUInfoTextField alloc] initWithFrame:NSZeroRect];
    [self styleLabel:label text:text bold:bold];
    return label;
}

- (void)styleLabel:(NSTextField *)label text:(NSString *)text bold:(BOOL)bold
{
    label.editable = NO;
    label.bezeled = NO;
    // Transparent: the theme's window background shows through instead of a
    // hard-coded box color. Force the flag so the GNUstep default (which can
    // paint a control-colored box) never applies.
    label.drawsBackground = NO;
    label.stringValue = text.length > 0 ? text : kUnknownValue;
    label.font = bold ? METRICS_FONT_SYSTEM_BOLD_11
                      : METRICS_FONT_SYSTEM_REGULAR_11;
    [(NSCell *)label.cell setLineBreakMode:NSLineBreakByTruncatingMiddle];
}

@end

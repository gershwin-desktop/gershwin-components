/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STDisksView.h"
#import "STAppearance.h"
#import "STCells.h"
#import "STFormat.h"
#include "STVolumes.h"
#include "STBar.h"

/* One disk (or the home folder) on the page: a soft card with its icon,
 * name, how full it is, and a Scan button. */
@interface STDiskRow : NSView
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *title;
@end

@implementation STDiskRow

- (BOOL)isFlipped
{
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect
{
    NSRect card = NSInsetRect([self bounds], 0.5, 0.5);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:card xRadius:METRICS_SPACE_8
                                                         yRadius:METRICS_SPACE_8];
    [[NSColor colorWithCalibratedWhite:1.0 alpha:0.92] set];
    [path fill];
    [[NSColor colorWithCalibratedWhite:0.0 alpha:0.12] set];
    [path stroke];
}

@end

@implementation STDisksView {
    NSMutableArray *_rows;
}

- (BOOL)isFlipped
{
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect
{
    [STSidebarColor() set];
    NSRectFill(dirtyRect);
}

+ (NSString *)titleForMountPath:(NSString *)path
{
    return STTitleForFolder(path);
}

/* Builds one card at "y" of the page; returns its height. */
- (CGFloat)addRowAt:(CGFloat)y left:(CGFloat)left width:(CGFloat)width icon:(NSImage *)icon
              title:(NSString *)title detail:(NSString *)detail total:(uint64_t)total
          available:(uint64_t)available path:(NSString *)path
{
    STDiskRow *row = [[STDiskRow alloc] initWithFrame:NSMakeRect(left, y, width, ST_DISK_ROW_HEIGHT)];
    row.path = path;
    row.title = title;

    NSImageView *image = [[NSImageView alloc]
        initWithFrame:NSMakeRect(METRICS_SPACE_12, (ST_DISK_ROW_HEIGHT - METRICS_ICON_SIDE) / 2,
                                 METRICS_ICON_SIDE, METRICS_ICON_SIDE)];
    [image setImage:icon];
    [image setImageScaling:NSImageScaleProportionallyUpOrDown];
    [row addSubview:image];

    NSButton *scan = STButton(NSLocalizedString(@"Scan", @"button on a disk"), self, @selector(scan:));
    NSRect sf = [scan frame];
    sf.origin.x = width - METRICS_SPACE_16 - NSWidth(sf);
    sf.origin.y = (ST_DISK_ROW_HEIGHT - NSHeight(sf)) / 2;
    [scan setFrame:sf];
    [scan setTag:(NSInteger)[_rows count]];
    [row addSubview:scan];

    CGFloat textLeft = METRICS_SPACE_12 + METRICS_ICON_SIDE + METRICS_SPACE_16;
    CGFloat textWidth = NSMinX(sf) - METRICS_SPACE_24 - textLeft;
    NSTextField *name = STLabel(title, METRICS_FONT_SYSTEM_BOLD_13);
    CGFloat lineGap = METRICS_SPACE_8 / 2;
    CGFloat block = NSHeight([name frame]) + lineGap;
    NSTextField *info = STLabel(detail, METRICS_FONT_SYSTEM_REGULAR_11);
    [info setTextColor:STQuietTextColor()];
    block += NSHeight([info frame]);
    /* a bar only where the size is known: the home folder has none */
    if (total > 0) {
        block += ST_CAPACITY_BAR_HEIGHT + lineGap;
    }
    CGFloat ty = (ST_DISK_ROW_HEIGHT - block) / 2;
    [name setFrame:NSMakeRect(textLeft, ty, textWidth, NSHeight([name frame]))];
    [row addSubview:name];
    ty += NSHeight([name frame]) + lineGap;
    if (total > 0) {
        /* on whole points, so the bar's outline is crisp */
        NSRect bar = NSMakeRect(textLeft, floor(ty), floor(textWidth), ST_CAPACITY_BAR_HEIGHT);
        STCapacityView *capacity = [[STCapacityView alloc] initWithFrame:bar];
        [capacity setTotal:total available:available];
        [row addSubview:capacity];
        ty += ST_CAPACITY_BAR_HEIGHT + lineGap;
    }
    [info setFrame:NSMakeRect(textLeft, ty, textWidth, NSHeight([info frame]))];
    [row addSubview:info];

    [self addSubview:row];
    [_rows addObject:row];
    return ST_DISK_ROW_HEIGHT;
}

- (void)reload
{
    for (NSView *v in [[self subviews] copy]) {
        [v removeFromSuperview];
    }
    _rows = [NSMutableArray array];

    CGFloat width = MIN(ST_DISKS_WIDTH, NSWidth([[self superview] bounds]) - 2 * METRICS_CONTENT_SIDE_MARGIN);
    CGFloat left = floor((NSWidth([[self superview] bounds]) - width) / 2);
    CGFloat y = METRICS_CONTENT_TOP_MARGIN + METRICS_SPACE_16;

    NSTextField *title = STLabel(NSLocalizedString(@"What would you like to look at?", @"disks page title"),
                                 METRICS_FONT_SYSTEM_BOLD_13);
    [title setFrameOrigin:NSMakePoint(left, y)];
    [self addSubview:title];
    y += NSHeight([title frame]) + METRICS_TITLE_MESSAGE_GAP;
    NSTextField *intro = STLabel(NSLocalizedString(@"Storage shows what takes up space, largest first, so you can "
                                                   @"decide what to move to the Trash.",
                                                   @"disks page explanation"),
                                 METRICS_FONT_SYSTEM_REGULAR_11);
    [intro setTextColor:STQuietTextColor()];
    [intro setFrameOrigin:NSMakePoint(left, y)];
    [self addSubview:intro];
    y += NSHeight([intro frame]) + METRICS_SPACE_20;

    /* the home folder first: it is where a person's own files are */
    y += [self addRowAt:y left:left width:width icon:STHomeIcon()
                  title:NSLocalizedString(@"Home folder", @"row title")
                 detail:NSLocalizedString(@"Your documents, pictures, music and downloads", @"home row")
                  total:0
              available:0
                   path:NSHomeDirectory()];
    y += METRICS_SPACE_8;

    size_t count = 0;
    st_mount *mounts = st_volumes_read(&count);
    count = mounts ? st_volumes_filter(mounts, count, [NSHomeDirectory() fileSystemRepresentation]) : 0;
    size_t i;
    for (i = 0; i < count; i++) {
        st_mount *m = &mounts[i];
        NSString *path = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:m->path
                                                                                    length:strlen(m->path)];
        /* The whole bar is the disk.  Free is what the user may still
         * write; the blocks the system keeps back count as used, so used
         * and free add up to the disk's size, in the bar and in the text,
         * and a disk whose user space is gone shows as full. */
        uint64_t segments[2];
        st_bar_segments(NULL, 0, m->total, m->available, segments);
        NSString *detail = [NSString stringWithFormat:NSLocalizedString(@"%@ of %@ used, %@ free",
                                                                        @"disk row: used, total, free"),
                                                      STFormatSize(segments[0]), STFormatSize(m->total),
                                                      STFormatSize(segments[1])];
        y += [self addRowAt:y left:left width:width icon:STDiskIcon()
                      title:[STDisksView titleForMountPath:path]
                     detail:detail
                      total:m->total
                  available:m->available
                       path:path];
        y += METRICS_SPACE_8;
    }
    free(mounts);

    y += METRICS_SPACE_12;
    NSButton *choose = STButton(NSLocalizedString(@"Choose Folder...", @"button"), self, @selector(chooseFolder:));
    [choose setFrameOrigin:NSMakePoint(left, y)];
    [self addSubview:choose];
    y += NSHeight([choose frame]) + METRICS_CONTENT_BOTTOM_MARGIN;

    NSRect frame = [self frame];
    frame.size.width = NSWidth([[self superview] bounds]);
    frame.size.height = MAX(y, NSHeight([[self superview] bounds]));
    [self setFrame:frame];
    [self setNeedsDisplay:YES];
}

- (void)scan:(id)sender
{
    NSInteger index = [sender tag];
    if (index < 0 || (NSUInteger)index >= [_rows count]) {
        return;
    }
    STDiskRow *row = _rows[(NSUInteger)index];
    [_delegate disksView:self scanPath:row.path title:row.title];
}

- (void)chooseFolder:(id)sender
{
    [_delegate disksViewChooseFolder:self];
}

@end

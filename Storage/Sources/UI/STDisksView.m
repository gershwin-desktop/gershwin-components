/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STDisksView.h"
#import "STAppearance.h"
#import "STCells.h"
#import "STFormat.h"
#import "STDisksLayout.h"
#include "STVolumes.h"
#include "STBar.h"

/* One disk (or the home folder) on the page: a soft card with its icon,
 * name, how full it is, and a Scan button. */
@interface STDiskRow : NSView
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *title;
@end

/* The cards are about as round as the window's top corners, on the
 * 2 px grid the spacing rules keep. */
#define ST_DISK_CARD_RADIUS METRICS_SPACE_8

@implementation STDiskRow

- (BOOL)isFlipped
{
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect
{
    /* half a point in, so the hairline falls on whole pixels */
    NSRect card = NSInsetRect([self bounds], 0.5, 0.5);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:card xRadius:ST_DISK_CARD_RADIUS
                                                         yRadius:ST_DISK_CARD_RADIUS];
    [STCardColor() set];
    [path fill];
    [STCardEdgeColor() set];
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
    NSButton *scan = STButton(NSLocalizedString(@"Scan", @"button on a disk"), self, @selector(scan:));
    NSTextField *name = STLabel(title, METRICS_FONT_SYSTEM_BOLD_13);
    NSTextField *info = STLabel(detail, METRICS_FONT_SYSTEM_REGULAR_11);
    [info setTextColor:STQuietTextColor()];
    /* a bar only where the size is known: the home folder has none */
    BOOL hasBar = total > 0;
    STDiskCardLayout l = STLayoutDiskCard(width, NSHeight([name frame]), NSHeight([info frame]),
                                          [scan frame].size, hasBar);

    STDiskRow *row = [[STDiskRow alloc] initWithFrame:NSMakeRect(left, y, width, l.height)];
    row.path = path;
    row.title = title;

    NSImageView *image = [[NSImageView alloc] initWithFrame:l.icon];
    [image setImage:icon];
    [image setImageScaling:NSImageScaleProportionallyUpOrDown];
    [row addSubview:image];

    [scan setFrame:l.button];
    [scan setTag:(NSInteger)[_rows count]];
    [row addSubview:scan];

    [name setFrame:l.name];
    [row addSubview:name];
    if (hasBar) {
        STCapacityView *capacity = [[STCapacityView alloc] initWithFrame:l.bar];
        [capacity setTotal:total available:available];
        [row addSubview:capacity];
    }
    [info setFrame:l.detail];
    [row addSubview:info];

    [self addSubview:row];
    [_rows addObject:row];
    return l.height;
}

- (void)reload
{
    for (NSView *v in [[self subviews] copy]) {
        [v removeFromSuperview];
    }
    _rows = [NSMutableArray array];

    /* Everything is laid out from the top of the contents first, then
     * moved down as a whole once their height is known, so the page can
     * center them. */
    NSRect visible = [[self superview] bounds];
    NSRect column = STDisksColumn(NSWidth(visible));
    CGFloat left = NSMinX(column), width = NSWidth(column);
    CGFloat y = 0;

    NSTextField *title = STLabel(NSLocalizedString(@"What would you like to look at?", @"disks page title"),
                                 METRICS_FONT_SYSTEM_BOLD_13);
    [title setFrameOrigin:NSMakePoint(left, y)];
    [self addSubview:title];
    y += NSHeight([title frame]) + STDisksTitleGap();
    NSTextField *intro = STLabel(NSLocalizedString(@"Storage shows what takes up space, largest first, so you can "
                                                   @"decide what to move to the Trash.",
                                                   @"disks page explanation"),
                                 METRICS_FONT_SYSTEM_REGULAR_11);
    [intro setTextColor:STQuietTextColor()];
    /* the explanation wraps within the column, however long a
     * translation makes it */
    [[intro cell] setWraps:YES];
    NSSize introSize = [[intro cell] cellSizeForBounds:NSMakeRect(0, 0, width, CGFLOAT_MAX)];
    [intro setFrame:NSMakeRect(left, y, width, ceil(introSize.height))];
    [self addSubview:intro];
    y += NSHeight([intro frame]) + STDisksListGap();

    /* the home folder first: it is where a person's own files are */
    y += [self addRowAt:y left:left width:width icon:STHomeIcon()
                  title:NSLocalizedString(@"Home folder", @"row title")
                 detail:NSLocalizedString(@"Your documents, pictures, music and downloads", @"home row")
                  total:0
              available:0
                   path:NSHomeDirectory()];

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
        y += STDisksCardGap();
        y += [self addRowAt:y left:left width:width icon:STDiskIcon()
                      title:[STDisksView titleForMountPath:path]
                     detail:detail
                      total:m->total
                  available:m->available
                       path:path];
    }
    free(mounts);

    y += STDisksListGap();
    NSButton *choose = STButton(NSLocalizedString(@"Choose Folder...", @"button"), self, @selector(chooseFolder:));
    [choose setFrameOrigin:NSMakePoint(left, y)];
    [self addSubview:choose];
    y += NSHeight([choose frame]);

    CGFloat top = STDisksContentTop(NSHeight(visible), y);
    for (NSView *v in [self subviews]) {
        [v setFrameOrigin:NSMakePoint(NSMinX([v frame]), NSMinY([v frame]) + top)];
    }

    NSRect frame = [self frame];
    frame.size.width = NSWidth(visible);
    frame.size.height = STDisksPageHeight(top, y, NSHeight(visible));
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

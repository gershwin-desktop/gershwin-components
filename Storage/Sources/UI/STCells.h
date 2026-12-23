/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The cells of the lists: a name with its icon, and a bar showing an
 * item's share of the folder.
 */

#import <AppKit/AppKit.h>

/// Shows an STItem: icon and name (quieter when it could not be read).
@interface STNameCell : NSCell
/// Room before the icon, so a list can line its icons up with what
/// stands above and below it.
@property (nonatomic) CGFloat leadingInset;
@end

/// Shows an NSArray of @[fraction, kind] as a soft bar in the kind's
/// color; kind -1 is a folder.
@interface STShareCell : NSCell
@end

/// A share bar: the share in "color" over a light track.
void STDrawCapacityBar(NSRect frame, double fraction, NSColor *color);

/// A bar the segments fill side by side in proportion to their sizes,
/// each in the color at its index; the last segment is free space, so it
/// gets no shine.
void STDrawSegmentBar(NSRect frame, const uint64_t *segments, NSArray *colors, size_t count);

/// A list whose Return sends "returnAction" to its target, as a double
/// click does, for the selected row.
@interface STListView : NSTableView
@property (nonatomic) SEL returnAction;
@end

/// Panes divided by a plain hairline, without a grip.
@interface STSplitView : NSSplitView
@end

/// A disk's capacity bar: the whole bar is the disk, used and free.
@interface STCapacityView : NSView
/// Bytes, from statvfs: the disk's size and what a user may still write.
- (void)setTotal:(uint64_t)total available:(uint64_t)available;
@end

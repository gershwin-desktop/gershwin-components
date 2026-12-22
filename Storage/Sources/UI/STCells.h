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
@end

/// Shows an NSArray of @[fraction, kind] as a soft bar in the kind's
/// colour; kind -1 is a folder.
@interface STShareCell : NSCell
@end

/// A capacity bar: used part in blue over a light track.
void STDrawCapacityBar(NSRect frame, double fraction, NSColor *color);

/// A view showing one capacity bar.
/// A list whose Return sends "returnAction" to its target, as a double
/// click does, for the selected row.
@interface STListView : NSTableView
@property (nonatomic) SEL returnAction;
@end

/// Panes divided by a plain hairline, without a grip.
@interface STSplitView : NSSplitView
@end

@interface STCapacityView : NSView
@property (nonatomic) double fraction;
@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Where you are: the folders from the scanned one down to the shown one,
 * each a click away.
 */

#import <AppKit/AppKit.h>

@interface STPathBar : NSView

/// The names to show, outermost first; the last is where you are.
@property (nonatomic, copy) NSArray *names;
@property (nonatomic, weak) id target;
/// Sent with the path bar; -clickedIndex says which name was clicked.
@property (nonatomic) SEL action;
@property (nonatomic, readonly) NSInteger clickedIndex;

@end

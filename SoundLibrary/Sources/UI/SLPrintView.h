/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/**
 * A song list laid out for paper: the list's name and totals on the first
 * page, then the column titles and as many rows as fit on every page.
 * It paginates itself for the paper chosen in the print panel.
 */
@interface SLPrintView : NSView

- (instancetype)initWithTitle:(NSString *)title tracks:(NSArray *)tracks;

@end

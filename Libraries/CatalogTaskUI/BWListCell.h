/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Draws an object value that adopts BWListEntry as two lines: the name in
   bold and the description below it in a dimmer, smaller font. */
@interface BWListCell : NSTextFieldCell
@end

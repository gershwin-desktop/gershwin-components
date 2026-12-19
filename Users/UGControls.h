/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* The controls the pane and its panels build, made one way. */

#import <AppKit/AppKit.h>

NSTextField *UGMakeLabel(NSString *text, NSTextAlignment alignment);
/* A label that wraps onto as many lines as its frame has room for. */
NSTextField *UGMakeWrappingLabel(NSFont *font);
NSButton *UGMakeButton(NSString *title, id target, SEL action);
NSButton *UGMakeCheckbox(NSString *title, id target, SEL action);
NSBox *UGMakeBox(NSString *title);

/* The width of the widest label's text. */
CGFloat UGWidestLabel(NSArray *labels);
/* label right-aligned in a row of a text field's height at rowY. */
void UGPlaceLabel(NSTextField *label, CGFloat x, CGFloat rowY, CGFloat width);

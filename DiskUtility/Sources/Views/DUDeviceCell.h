/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

// A row of the device list: a small icon and the name beside it.
@interface DUDeviceCell : NSTextFieldCell
@property (nonatomic, strong) NSImage *icon;
// Empty space before the icon.
@property (nonatomic) CGFloat indentation;
@end

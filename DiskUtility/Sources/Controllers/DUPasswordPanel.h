/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

// Asks for a password in a small modal panel.
@interface DUPasswordPanel : NSObject
// A new password, typed twice, with a warning that it cannot be recovered.
// nil when canceled. Only returns passwords ZFS accepts.
+ (NSString *)newPasswordForVolumeNamed:(NSString *)name;
// The password of an existing volume; nil when canceled. failed shows that
// the last one was wrong.
+ (NSString *)passwordForVolumeNamed:(NSString *)name failed:(BOOL)failed;
@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* An editor for a fixed set of defaults in the global domain. */

#import <AppKit/AppKit.h>
#import <PreferencePanes/PreferencePanes.h>

@interface Defaults : NSPreferencePane <NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate>
@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The system's time zone and whether the hardware clock keeps UTC. */

#import <AppKit/AppKit.h>
#import <PreferencePanes/PreferencePanes.h>

@interface TimeZone : NSPreferencePane <NSTextFieldDelegate>
@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* When the system takes snapshots of the home folder and how long it keeps
 * them.  Every change is written at once. */

#import <PreferencePanes/PreferencePanes.h>

@interface RewindPane : NSPreferencePane
/* Whose schedule it is: the user's home folder. */
- (NSString *)homeFolder;
@end

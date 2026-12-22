/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** The processes at work in one Windows folder. */
@interface BTProcessList : NSObject

/**
 * Command lines of all processes of this person that have the folder as
 * their WINEPREFIX.  Wine detaches its processes, so their parents tell
 * nothing.
 */
+ (NSArray *)commandLinesInPrefix:(NSString *)directory;

@end

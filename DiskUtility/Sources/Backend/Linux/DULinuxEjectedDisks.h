/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#if defined(__linux__)

#import <Foundation/Foundation.h>

// Which plugged-in disks this application ejected. A USB stick then reports
// size 0, but a disk in a USB enclosure keeps its size and only loses its
// partitions, so an ordinary user cannot tell it from an empty disk.
@interface DULinuxEjectedDisks : NSObject

+ (void)noteEjected:(NSString *)devicePath;
+ (void)noteStarted:(NSString *)devicePath;

// NO again once the disk was unplugged or the computer restarted.
+ (BOOL)isEjected:(NSString *)devicePath;

// A disk that was read and is really empty. Forgotten as soon as it has
// content, for after that an empty look means something else.
+ (void)noteEmpty:(NSString *)devicePath;
+ (void)noteContent:(NSString *)devicePath;
+ (BOOL)isEmpty:(NSString *)devicePath;

@end

#endif /* defined(__linux__) */

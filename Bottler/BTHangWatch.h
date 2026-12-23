/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * Tells a silent installer that waits for something that never comes from one
 * that works.  Some of these keep the processor a little busy, so that alone
 * says nothing: a hanging one shows no window, writes nothing, and needs less
 * than a quarter of one processor.
 */
@interface BTHangWatch : NSObject
{
    NSString *_directory;
    NSDictionary *_last;
    NSDate *_lastLook;
    NSDate *_quietSince;
    NSDate *_askingSince;
}

/** For all processes that use this Windows folder. */
- (id)initWithPrefixDirectory:(NSString *)directory;
/** Seconds without a sign of work.  Looks every two seconds at most. */
- (NSTimeInterval)quietTime;
/** Whether it shows a window and has done nothing else for some seconds. */
- (BOOL)isAsking;

@end

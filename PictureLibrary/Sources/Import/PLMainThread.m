/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLMainThread.h"

@interface PLMainThreadRunner : NSObject
@end

@implementation PLMainThreadRunner

+ (void)runBlock:(id)block
{
    ((void (^)(void))block)();
}

@end

void PLOnMainThread(void (^block)(void))
{
    [PLMainThreadRunner performSelectorOnMainThread:@selector(runBlock:) withObject:[block copy] waitUntilDone:NO];
}

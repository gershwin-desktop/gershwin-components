/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuDOWorker.h"

#include <pthread.h>

@interface MenuDOWorkerRunner : NSObject
+ (void)threadMain:(id)unused;
+ (void)runBlock:(void (^)(void))block;
@end

static NSThread *workerThread = nil;
static pthread_mutex_t startLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t startCond = PTHREAD_COND_INITIALIZER;
static BOOL workerReady = NO;
static NSPort *keepAlivePort = nil;

@implementation MenuDOWorkerRunner

+ (void)threadMain:(id)unused
{
    @autoreleasepool {
        /* A port keeps the run loop running when no block is queued: with
           no input source -run returns at once and the thread would end.
           The run loop does not keep the port, so it is held here. */
        keepAlivePort = [NSPort port];
        [[NSRunLoop currentRunLoop] addPort:keepAlivePort forMode:NSDefaultRunLoopMode];
        pthread_mutex_lock(&startLock);
        workerReady = YES;
        pthread_cond_broadcast(&startCond);
        pthread_mutex_unlock(&startLock);
    }
    for (;;) {
        @autoreleasepool {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                     beforeDate:[NSDate distantFuture]];
        }
    }
}

+ (void)runBlock:(void (^)(void))block
{
    @autoreleasepool {
        block();
    }
}

@end

NSThread *MenuDOWorkerThread(void)
{
    pthread_mutex_lock(&startLock);
    if (workerThread == nil) {
        workerThread = [[NSThread alloc] initWithTarget:[MenuDOWorkerRunner class]
                                               selector:@selector(threadMain:)
                                                 object:nil];
        [workerThread setName:@"MenuDOWorker"];
        [workerThread start];
    }
    /* performSelector:onThread: needs the thread's run loop, so a block
       given before it exists would be lost. */
    while (!workerReady) {
        pthread_cond_wait(&startCond, &startLock);
    }
    pthread_mutex_unlock(&startLock);
    return workerThread;
}

void MenuDOWorkerPerform(void (^block)(void))
{
    if (block == nil) {
        return;
    }
    [MenuDOWorkerRunner performSelector:@selector(runBlock:)
                               onThread:MenuDOWorkerThread()
                             withObject:[block copy]
                          waitUntilDone:NO];
}

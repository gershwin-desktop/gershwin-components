/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The thread for Distributed Objects: blocks run off the main thread, all
   on the same thread, in the order given, and the thread and its connection
   stay, so no connection is torn down when a thread ends. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuDOWorker.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSCondition *done = [NSCondition new];
  NSMutableArray *order = [NSMutableArray array];
  NSMutableSet *threads = [NSMutableSet set];
  NSMutableSet *connections = [NSMutableSet set];
  __block BOOL offMain = YES;
  __block NSUInteger finished = 0;
  const NSUInteger count = 50;

  START_SET("blocks on the worker thread")
    NSUInteger i;
    for (i = 0; i < count; i++)
      {
        NSNumber *n = [NSNumber numberWithUnsignedInteger: i];
        MenuDOWorkerPerform(^{
          [done lock];
          if ([NSThread isMainThread])
            {
              offMain = NO;
            }
          [order addObject: n];
          [threads addObject: [NSValue valueWithNonretainedObject: [NSThread currentThread]]];
          [connections addObject: [NSValue valueWithNonretainedObject:
            [NSConnection defaultConnection]]];
          finished++;
          [done signal];
          [done unlock];
        });
      }
    MenuDOWorkerPerform(nil);

    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 10];
    [done lock];
    while (finished < count && [done waitUntilDate: limit])
      {
      }
    [done unlock];

    PASS(finished == count, "every block ran");
    PASS(offMain, "none on the main thread");
    PASS([threads count] == 1, "all on one thread");
    PASS([connections count] == 1, "which keeps one connection for them all");
    BOOL inOrder = YES;
    for (i = 0; i < [order count]; i++)
      {
        if ([[order objectAtIndex: i] unsignedIntegerValue] != i)
          {
            inOrder = NO;
          }
      }
    PASS(inOrder, "in the order they were given");
    PASS(MenuDOWorkerThread() == MenuDOWorkerThread(), "the worker is started once");
  END_SET("blocks on the worker thread")

  START_SET("the worker stays")
    [NSThread sleepForTimeInterval: 0.5];
    PASS(![MenuDOWorkerThread() isFinished], "the thread runs on when idle");
    PASS([MenuDOWorkerThread() isExecuting], "and keeps running");
  END_SET("the worker stays")

  [done release];
  [pool release];
  return 0;
}

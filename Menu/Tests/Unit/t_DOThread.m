/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Distributed Objects thread: blocks run in order and never on the
   main thread, a failing block does not end it, delayed blocks wait, the
   server name is registered and registered again once lost, and a name
   nobody serves gives no connection.  The names carry the test's pid, so
   nothing of a running Menu is touched. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBDOThread.h"

@interface DOTestRoot : NSObject
- (int)answer;
@end

@implementation DOTestRoot
- (int)answer
{
    return 42;
}
@end

/* Runs the main run loop until done() says so or timeout passes. */
static BOOL Wait(BOOL (^done)(void), NSTimeInterval timeout)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:timeout];
    while (!done() && [end timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return done();
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    MBDOThread *thread = [[MBDOThread alloc] init];
    NSString *name = [NSString stringWithFormat:@"t_DOThread.Server.%d", (int)getpid()];

    START_SET("blocks")
        NSMutableArray *order = [NSMutableArray array];
        __block BOOL onMain = NO;
        NSLock *lock = [[NSLock new] autorelease];
        for (int i = 0; i < 50; i++) {
            [thread perform:^{
                if ([NSThread isMainThread]) {
                    onMain = YES;
                }
                [lock lock];
                [order addObject:@(i)];
                [lock unlock];
            }];
        }
        PASS(Wait(^BOOL { [lock lock]; BOOL done = [order count] == 50; [lock unlock]; return done; },
                  5), "every block runs");
        BOOL inOrder = YES;
        for (int i = 0; i < 50; i++) {
            inOrder = inOrder && [[order objectAtIndex:i] intValue] == i;
        }
        PASS(inOrder, "in the order given");
        PASS(!onMain, "never on the main thread");

        __block BOOL after = NO;
        [thread perform:^{
            [NSException raise:@"DOTestFailure" format:@"a block that fails"];
        }];
        [thread perform:^{
            after = YES;
        }];
        PASS(Wait(^BOOL { return after; }, 5), "a block that raises does not end the thread");

        __block NSDate *ran = nil;
        NSDate *start = [NSDate date];
        [thread perform:^{
            ran = [[NSDate date] retain];
        } afterDelay:0.3];
        PASS(Wait(^BOOL { return ran != nil; }, 5), "a delayed block runs");
        PASS([ran timeIntervalSinceDate:start] >= 0.29, "after its delay");
        [ran release];
        [thread perform:nil];
        PASS(YES, "no block is nothing to run");
    END_SET("blocks")

    START_SET("the server name")
        DOTestRoot *root = [[DOTestRoot new] autorelease];
        __block int registrations = 0;
        __block BOOL registeredOnMain = YES;
        [thread serve:root name:name registered:^{
            registrations++;
            registeredOnMain = registeredOnMain && [NSThread isMainThread];
        }];
        PASS(Wait(^BOOL { return registrations == 1; }, 5), "the name is registered");
        PASS(registeredOnMain, "registered is told on the main thread");
        PASS(thread.serving, "the thread says it serves");

        NSConnection *client = [NSConnection connectionWithRegisteredName:name host:nil];
        [client setReplyTimeout:2];
        [client setRequestTimeout:2];
        PASS([(DOTestRoot *)[client rootProxy] answer] == 42, "a client reaches the root object");

        [thread checkNameNow];
        Wait(^BOOL { return NO; }, 0.3);
        PASS(registrations == 1, "a name that leads here is left alone");

        /* As after a name server restart (Q105). */
        [[NSPortNameServer systemDefaultPortNameServer] removePortForName:name];
        PASS([[NSPortNameServer systemDefaultPortNameServer] portForName:name] == nil,
             "the name is lost");
        [thread checkNameNow];
        PASS(Wait(^BOOL { return registrations == 2; }, 5), "and registered again");
        NSConnection *again = [NSConnection connectionWithRegisteredName:name host:nil];
        [again setReplyTimeout:2];
        [again setRequestTimeout:2];
        PASS([(DOTestRoot *)[again rootProxy] answer] == 42, "where clients reach it");
    END_SET("the server name")

    START_SET("connections")
        __block NSConnection *none = (id)@"unset";
        __block NSConnection *server = nil;
        __block BOOL timeouts = NO;
        [thread perform:^{
            none = [thread connectionTo:@"t_DOThread.nobody.serves.this" died:nil];
            server = [thread connectionTo:name died:nil];
            timeouts = [server requestTimeout] == MBDOThreadTimeout
                       && [server replyTimeout] == MBDOThreadTimeout;
        }];
        PASS(Wait(^BOOL { return server != nil; }, 5), "a served name gives a connection");
        PASS(none == nil, "a name nobody serves gives none");
        PASS(timeouts, "with the 2 s timeouts both ways");
        __block NSConnection *kept = nil;
        [thread perform:^{
            kept = [thread connectionTo:name died:nil];
        }];
        PASS(Wait(^BOOL { return kept != nil; }, 5) && kept == server, "the connection is kept");
        __block NSConnection *fresh = nil;
        [thread perform:^{
            [thread dropConnectionTo:name];
            fresh = [thread connectionTo:name died:nil];
        }];
        PASS(Wait(^BOOL { return fresh != nil; }, 5), "a dropped one is looked up again");
    END_SET("connections")

    [pool release];
    return 0;
}

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* How often pushed menus are applied, per window or program, and that the
   newest push held back is applied later, unless the program that sent
   it has ended meanwhile; headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuPushGate.h"
#include <sys/wait.h>
#include <unistd.h>

/* Pushes a, then b too soon, from a program; whether b is applied once
   its time comes, the program having ended (or not) while b waits. */
static BOOL HeldPushApplied(MenuPushGate *gate, id source, pid_t (^program)(void),
                            void (^meanwhile)(void))
{
    dispatch_queue_t queue = dispatch_queue_create("t_MenuPushGate", NULL);
    __block volatile BOOL applied = NO;
    BOOL first = [gate passPushFrom:source program:program queue:queue again:^{}];
    BOOL second = [gate passPushFrom:source program:program queue:queue again:^{
        applied = YES;
    }];
    if (meanwhile) {
        meanwhile();
    }
    usleep((useconds_t)(gate.interval * 1e6) + 150000);
    dispatch_sync(queue, ^{});
    dispatch_release(queue);
    return first && !second && applied;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    START_SET("MenuPushGate");
    {
        MenuPushGate *gate = [[MenuPushGate alloc] initWithInterval:0.1];
        NSUInteger t1 = 0, t2 = 0, t3 = 0;
        NSTimeInterval delay = -1;

        PASS([gate offerPushFrom:@1 at:10 ticket:&t1 delay:&delay] == MenuPushApplyNow,
             "a first push from a window is applied at once");
        PASS([gate offerPushFrom:@2 at:10.01 ticket:&t2 delay:&delay] == MenuPushApplyNow,
             "a push from another window right after it is applied too");
        PASS([gate offerPushFrom:@"client" at:10.02 ticket:&t2 delay:&delay] == MenuPushApplyNow,
             "and one from a program's own menus");

        PASS([gate offerPushFrom:@1 at:10.04 ticket:&t2 delay:&delay] == MenuPushApplyLater
                 && delay > 0.06 - 0.0001 && delay < 0.08,
             "a push within the interval waits until it ends");
        PASS([gate ticket:t2 isLatestFrom:@1], "it is the newest push from its window");
        PASS([gate offerPushFrom:@1 at:10.05 ticket:&t3 delay:&delay] == MenuPushApplyLater
                 && ![gate ticket:t2 isLatestFrom:@1] && [gate ticket:t3 isLatestFrom:@1],
             "a newer push replaces it");
        PASS([gate offerPushFrom:@1 at:10.11 ticket:&t1 delay:&delay] == MenuPushApplyNow,
             "offered again after the interval, the newest push is applied");
        PASS(![gate ticket:t3 isLatestFrom:@1],
             "and a push applied meanwhile makes a waiting one stale");
        PASS(![gate ticket:t1 isLatestFrom:@99], "an unknown source has no pushes");

        PASS([gate offerPushFrom:@1 at:5 ticket:&t1 delay:&delay] == MenuPushApplyNow,
             "a clock that went back does not hold pushes for long");

        MenuPushGate *many = [[MenuPushGate alloc] initWithInterval:0.05];
        for (unsigned long w = 0; w < 200; w++) {
            [many offerPushFrom:@(w) at:0 ticket:NULL delay:NULL];
        }
        [many offerPushFrom:@1000 at:100 ticket:NULL delay:NULL];
        PASS(many.sourceCount < 200, "sources quiet for long are forgotten when many are kept");
        PASS(MenuPushGateNow() > 0, "the clock runs");
        [gate release];
        [many release];
    }
    END_SET("MenuPushGate");

    START_SET("a held push and its program");
    {
        MenuPushGate *gate = [[MenuPushGate alloc] initWithInterval:0.05];
        PASS(HeldPushApplied(gate, @1, ^pid_t { return getpid(); }, nil),
             "a held push of a running program is applied when its time comes");
        PASS(HeldPushApplied(gate, @2, nil, nil),
             "and one whose program is not known");

        __block pid_t child = 0;
        PASS(!HeldPushApplied(gate, @3, ^pid_t { return child; }, ^{
                 child = fork();
                 if (child == 0) {
                     _exit(0);
                 }
                 /* Ended, not yet reaped, as a crashed program may be. */
                 usleep(20000);
             }),
             "a held push of a program that ended meanwhile is dropped");
        waitpid(child, NULL, 0);
        PASS(!HeldPushApplied(gate, @4, ^pid_t { return child; }, nil),
             "and one of a program that is gone");
        [gate release];
    }
    END_SET("a held push and its program");
    [pool release];
    return 0;
}

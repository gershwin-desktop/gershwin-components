/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* How often pushed menus are applied, per window or program, and that the
   newest push held back is applied later; headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuPushGate.h"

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
    [pool release];
    return 0;
}

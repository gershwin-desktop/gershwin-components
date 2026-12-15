/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* When the search box under the menu bar closes because the focus went
   elsewhere; headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ActionSearchFocus.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    START_SET("ActionSearchFocus");
    {
        ActionSearchFocusLoss losses[] = {
            ActionSearchFocusLossPanelResignedKey,
            ActionSearchFocusLossMenuResignedActive,
            ActionSearchFocusLossOtherWindowActive,
        };
        BOOL hiddenCloses = NO, settlingCloses = NO, openStays = NO;
        for (int i = 0; i < 3; i++) {
            for (int choosing = 0; choosing < 2; choosing++) {
                hiddenCloses |= ActionSearchClosesOnFocusLoss(ActionSearchPhaseHidden, losses[i], choosing);
                settlingCloses |= ActionSearchClosesOnFocusLoss(ActionSearchPhaseSettling, losses[i], choosing);
            }
            openStays |= !ActionSearchClosesOnFocusLoss(ActionSearchPhaseOpen, losses[i], NO);
        }
        PASS(!hiddenCloses, "a hidden box has nothing to close");
        PASS(!settlingCloses, "a box still settling is not closed by focus moves");
        PASS(!openStays, "an open box closes on every focus loss");
        PASS(!ActionSearchClosesOnFocusLoss(ActionSearchPhaseOpen, ActionSearchFocusLossPanelResignedKey, YES),
             "the list of results taking the key window does not close it");
        PASS(ActionSearchClosesOnFocusLoss(ActionSearchPhaseOpen, ActionSearchFocusLossMenuResignedActive, YES)
                 && ActionSearchClosesOnFocusLoss(ActionSearchPhaseOpen, ActionSearchFocusLossOtherWindowActive, YES),
             "another program taking over closes it while results are listed");
        PASS(ActionSearchSettleTime > 0 && ActionSearchSettleTime < 0.5, "settling is brief");
    }
    END_SET("ActionSearchFocus");
    [pool release];
    return 0;
}

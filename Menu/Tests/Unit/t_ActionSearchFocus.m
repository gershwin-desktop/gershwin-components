/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* When the search box under the menu bar closes because the focus went
   elsewhere, and when a late try to give it the keyboard acts; headless. */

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

    START_SET("late keyboard tries");
    {
        PASS(ActionSearchRefocusApplies(ActionSearchPhaseSettling, 3, 3)
                 && ActionSearchRefocusApplies(ActionSearchPhaseOpen, 3, 3),
             "a try for the showing that is up acts");
        PASS(!ActionSearchRefocusApplies(ActionSearchPhaseHidden, 3, 3),
             "a box closed since (a result chosen at once) is not brought back");
        PASS(!ActionSearchRefocusApplies(ActionSearchPhaseOpen, 3, 4),
             "a try for an earlier showing does nothing to a later one");
    }
    END_SET("late keyboard tries");
    [pool release];
    return 0;
}

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ActionSearchFocus.h"

const NSTimeInterval ActionSearchSettleTime = 0.05;

BOOL ActionSearchClosesOnFocusLoss(ActionSearchPhase phase, ActionSearchFocusLoss loss,
                                   BOOL choosingResult)
{
    if (phase != ActionSearchPhaseOpen) {
        return NO;
    }
    if (loss == ActionSearchFocusLossPanelResignedKey && choosingResult) {
        return NO;
    }
    return YES;
}

BOOL ActionSearchRefocusApplies(ActionSearchPhase phase, NSUInteger scheduledShowing,
                                NSUInteger currentShowing)
{
    return phase != ActionSearchPhaseHidden && scheduledShowing == currentShowing;
}

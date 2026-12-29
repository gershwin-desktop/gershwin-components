/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The search box under the menu bar closes when the user turns to
 * something else.  Right after it opens, the window manager and GNUstep
 * still move the focus around for it, and those moves must not close it;
 * so it settles for a moment first. */

typedef NS_ENUM(NSInteger, ActionSearchPhase) {
    ActionSearchPhaseHidden,
    /* Just shown: losing the focus does not close it yet. */
    ActionSearchPhaseSettling,
    /* Shown, and closed when the focus goes elsewhere. */
    ActionSearchPhaseOpen,
};

typedef NS_ENUM(NSInteger, ActionSearchFocusLoss) {
    /* The box's panel stopped being the key window. */
    ActionSearchFocusLossPanelResignedKey,
    /* Menu stopped being the active application. */
    ActionSearchFocusLossMenuResignedActive,
    /* A window of another program became the active window. */
    ActionSearchFocusLossOtherWindowActive,
};

/* How long the box settles after it is shown, in seconds. */
extern const NSTimeInterval ActionSearchSettleTime;

/* Whether a focus loss closes the box.  choosingResult: the list of results
   is open, which takes the key window from the panel while the user picks. */
BOOL ActionSearchClosesOnFocusLoss(ActionSearchPhase phase, ActionSearchFocusLoss loss,
                                   BOOL choosingResult);

/* Whether a late try to give the box the keyboard, made for the showing
   counted scheduledShowing, may still act: only while that showing is
   still up.  A box closed meanwhile (a result chosen with Return right
   after a quick query) must not be ordered front again. */
BOOL ActionSearchRefocusApplies(ActionSearchPhase phase, NSUInteger scheduledShowing,
                                NSUInteger currentShowing);

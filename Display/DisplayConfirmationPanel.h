/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Asks whether to keep display settings that were just applied, counting
 * down to an automatic revert. Laid out like an alert: icon at the left,
 * a bold question, the explanation and the remaining time beside it, and
 * Revert and Keep in the lower right corner. The buttons carry `tag` and
 * send their actions to `target`. */
@interface DisplayConfirmationPanel : NSPanel
{
    NSTextField *countdownLabel;
}

- (id)initWithIcon:(NSImage *)icon
            target:(id)target
      revertAction:(SEL)revertAction
        keepAction:(SEL)keepAction
               tag:(NSInteger)tag;

- (void)setSecondsLeft:(int)seconds;

@end

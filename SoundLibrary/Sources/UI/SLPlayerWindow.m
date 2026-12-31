/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPlayerWindow.h"

@implementation SLPlayerWindow
{
    __unsafe_unretained id _playPauseTarget;
}

- (void)setPlayPauseTarget:(id)target
{
    _playPauseTarget = target;
}

// Before any view sees the key: tables, lists and buttons would each take
// the space for themselves
- (void)sendEvent:(NSEvent *)event
{
    if ([event type] == NSKeyDown
        && [[event charactersIgnoringModifiers] isEqualToString:@" "]
        && !([event modifierFlags] & (NSCommandKeyMask | NSControlKeyMask | NSAlternateKeyMask))
        && ![[self firstResponder] isKindOfClass:[NSText class]]) {
        if (![event isARepeat]) {
            [NSApp sendAction:@selector(playPause:) to:_playPauseTarget from:self];
        }
        return;
    }
    [super sendEvent:event];
}

@end

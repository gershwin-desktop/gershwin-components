/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBMenuKeyboard.h"

@implementation MBMenuKeyboard
{
    void (^_grab)(BOOL take);
    BOOL _tracking;
    /* Return or Space went to the menu since tracking began. */
    BOOL _choosingByKey;
}

- (instancetype)initWithGrab:(void (^)(BOOL take))grab
{
    self = [super init];
    if (self) {
        _grab = [grab copy];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(menuWillSendAction:)
                                                     name:NSMenuWillSendActionNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)beginTracking
{
    if (_tracking) {
        return;
    }
    _tracking = YES;
    _choosingByKey = NO;
    _grab(YES);
}

- (void)endTracking
{
    if (!_tracking) {
        return;
    }
    _tracking = NO;
    _grab(NO);
}

- (void)menuWillSendAction:(NSNotification *)notification
{
    BOOL byKey = _tracking && _choosingByKey;
    [self endTracking];
    if (!byKey) {
        return;
    }
    /* The theme carries out an item chosen with Return but leaves the
       bar's tracking loop running until a button release; until then the
       program does not act on the item and the title stays highlighted.
       With no title highlighted the release chooses nothing (Q241). */
    NSMenu *root = [notification object];
    while ([root supermenu] != nil) {
        root = [root supermenu];
    }
    id view = [root menuRepresentation];
    if ([view isKindOfClass:[NSMenuView class]]) {
        [(NSMenuView *)view setHighlightedItemIndex:-1];
    }
    NSEvent *release = [NSEvent mouseEventWithType:NSLeftMouseUp location:NSZeroPoint
                                     modifierFlags:0
                                         timestamp:[NSDate timeIntervalSinceReferenceDate]
                                      windowNumber:0 context:nil eventNumber:0 clickCount:1
                                          pressure:0.0];
    [NSApp postEvent:release atStart:NO];
}

- (void)deliverCharacter:(unichar)character keycode:(unsigned int)keycode
{
    if (!_tracking) {
        return;
    }
    if (character == '\r' || character == ' ') {
        _choosingByKey = YES;
    }
    /* The theme's tracking reads key events from the queue while a menu
       is open and gives them to the deepest open menu. */
    NSString *characters = [NSString stringWithCharacters:&character length:1];
    NSEvent *key = [NSEvent keyEventWithType:NSKeyDown location:NSZeroPoint modifierFlags:0
                                   timestamp:[NSDate timeIntervalSinceReferenceDate]
                                windowNumber:0 context:nil characters:characters
                 charactersIgnoringModifiers:characters isARepeat:NO
                                     keyCode:(unsigned short)keycode];
    [NSApp postEvent:key atStart:NO];
}

@end

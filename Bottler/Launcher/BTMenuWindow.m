/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTMenuWindow.h"

@implementation BTMenuWindow

@synthesize number = _number;
@synthesize xWindow = _xWindow;
@synthesize process = _process;
@synthesize helper = _helper;
@synthesize answer = _answer;
@synthesize shown = _shown;
@synthesize shownAnswer = _shownAnswer;
@synthesize enabled = _enabled;
@synthesize barHidden = _barHidden;
@synthesize serial = _serial;
@synthesize readAt = _readAt;
@synthesize silentUntil = _silentUntil;
@synthesize pressedAt = _pressedAt;

- (void)dealloc
{
    [_helper release];
    [_answer release];
    [_shown release];
    [_shownAnswer release];
    [super dealloc];
}

- (NSDictionary *)menuData
{
    return [_answer menuDataEnabled:_enabled];
}

- (void)noteShown:(NSDictionary *)menuData
{
    [self setShown:menuData];
    [self setShownAnswer:menuData == nil ? nil : _answer];
}

@end

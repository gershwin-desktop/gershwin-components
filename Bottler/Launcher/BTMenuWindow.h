/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTMenuAnswer.h"
#import "BTMenuHelper.h"

/** A window with menus, as far as Menu has to know it. */
@interface BTMenuWindow : NSObject
{
    unsigned int _number;
    unsigned int _xWindow;
    pid_t _process;
    BTMenuHelper *_helper;
    BTMenuAnswer *_answer;
    NSDictionary *_shown;
    BTMenuAnswer *_shownAnswer;
    BOOL _enabled;
    BOOL _barHidden;
    unsigned int _serial;
    NSTimeInterval _readAt;
    NSTimeInterval _silentUntil;
    NSTimeInterval _pressedAt;
}
/** In Windows and in the desktop. */
@property (nonatomic, assign) unsigned int number;
@property (nonatomic, assign) unsigned int xWindow;
@property (nonatomic, assign) pid_t process;
@property (nonatomic, retain) BTMenuHelper *helper;
@property (nonatomic, retain) BTMenuAnswer *answer;
/** What Menu has got last, and from what: the places of its items count. */
@property (nonatomic, retain) NSDictionary *shown;
@property (nonatomic, retain) BTMenuAnswer *shownAnswer;
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL barHidden;
/** The reading under way, or 0. */
@property (nonatomic, assign) unsigned int serial;
@property (nonatomic, assign) NSTimeInterval readAt;
/** It did not answer; nobody waits for it before that time. */
@property (nonatomic, assign) NSTimeInterval silentUntil;
/** When the menu bar was pressed, or 0 once the menus are closed for sure. */
@property (nonatomic, assign) NSTimeInterval pressedAt;

/** The present menus as Menu wants them. */
- (NSDictionary *)menuData;
/** Notes that Menu has them, or, with nil, that it has none. */
- (void)noteShown:(NSDictionary *)menuData;
@end

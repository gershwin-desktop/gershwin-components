/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTMenuAnswer.h"

typedef NS_ENUM(NSInteger, BTMenuEventKind) {
    /* A window's menus, also those of a window that is new. */
    BTMenuEventMenu,
    BTMenuEventGone,
    BTMenuEventEnabled,
    BTMenuEventActive,
    /* There are programs only the other helper can read. */
    BTMenuEventOther,
    /* The end of something that was asked for, in result. */
    BTMenuEventDone
};

/** One message of the helper (WindowsMenus/MenuHelper.c lists them). */
@interface BTMenuEvent : NSObject
{
    BTMenuEventKind _kind;
    unsigned int _serial;
    unsigned int _window;
    unsigned int _xWindow;
    BOOL _enabled;
    NSString *_result;
    BTMenuAnswer *_answer;
}
@property (nonatomic, assign) BTMenuEventKind kind;
@property (nonatomic, assign) unsigned int serial;
@property (nonatomic, assign) unsigned int window;
@property (nonatomic, assign) unsigned int xWindow;
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, copy) NSString *result;
/** Nil when what came is no menu. */
@property (nonatomic, retain) BTMenuAnswer *answer;
@end

/** Turns what a helper writes, in pieces of any size, into messages. */
@interface BTMenuStream : NSObject
{
    NSMutableData *_rest;
    BTMenuEvent *_menu;
    NSMutableArray *_lines;
    NSUInteger _missing;
    NSUInteger _menuBytes;
    BOOL _damaged;
}

/**
 * The messages completed by these bytes.  Nil when the helper does not keep
 * to its rules; nothing it writes afterwards is of any use.
 */
- (NSArray *)eventsFromBytes:(const void *)bytes length:(NSUInteger)length;

@end

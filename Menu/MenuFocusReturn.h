/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Menu takes the keyboard for a moment of its own (the search box under the
 * menu bar) without the window manager making one of its windows the
 * active window: _NET_ACTIVE_WINDOW keeps naming the frontmost application.
 * When the box goes away, X hands the focus to the root window, so the
 * application still looks frontmost but no longer gets the keys.  These
 * helpers hand the keyboard back to the window that was frontmost, unless
 * the user has given it to another program meanwhile. */

/* Who has the keyboard when Menu is about to give it up. */
typedef NS_ENUM(NSInteger, MenuKeyboardHolder) {
    /* One of Menu's own windows. */
    MenuKeyboardHolderMenu,
    /* No window: None, PointerRoot or the root window. */
    MenuKeyboardHolderNobody,
    /* A window of another program, which the user chose meanwhile. */
    MenuKeyboardHolderOther
};

/* The window to activate so that the keyboard goes back where it was before
 * Menu took it, or 0 to leave the focus alone: when nothing was frontmost,
 * when that window is gone, or when another program has the keyboard. */
unsigned long MenuFocusReturnTarget(unsigned long previousWindow,
                                    BOOL previousWindowViewable,
                                    MenuKeyboardHolder holder);

/* Whether closing the search box after the chosen result hands the keyboard
 * back to the window that was frontmost.  Not for a result that brings a
 * program forward (an application under Applications, a program to run):
 * handing the keyboard back would make the old window frontmost again after
 * the program came forward, and a program without windows (Terminal after
 * its last window closed) would lose the menu bar to it. */
BOOL MenuFocusReturnAfterSearchResult(NSString *kind, SEL action);

@interface MenuFocusReturn : NSObject

/* The active window, or 0 when there is none or it is one of Menu's own. */
+ (unsigned long)frontmostWindowOfOtherProgram;

/* Who has the X input focus now. */
+ (MenuKeyboardHolder)currentKeyboardHolder;

/* Asks the window manager to activate previousWindow again when
 * MenuFocusReturnTarget says so, the way a pager does, so that the
 * application is told it has the focus and makes its window key.  Returns
 * whether a request was sent. */
+ (BOOL)returnKeyboardToWindow:(unsigned long)previousWindow;

@end

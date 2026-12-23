/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTMenuHelper.h"

/**
 * Shows the menus of the Windows program in the menu bar of the desktop.
 * Runs in the run loop it is started in and waits there for nothing longer
 * than a fraction of a second: a program or a Menu that hangs costs the
 * other nothing.  A window's own menu bar goes away only once Menu has the
 * menus, and comes back when Menu ends.
 */
@interface BTMenuBridge : NSObject <BTMenuHelperOwner>
{
    BTPrefix *_prefix;
    NSString *_programs;
    /* Architecture ("64", "32") -> BTMenuHelper, or NSNull once it ended. */
    NSMutableDictionary *_helpers;
    /* Number of the window in Windows -> BTMenuWindow. */
    NSMutableDictionary *_windows;
    /* The processes that own windows. */
    NSMutableSet *_processes;
    /* Those of them whose menus Menu may be given. */
    NSMutableSet *_introduced;
    /* [helper, event] that came while something else was at work. */
    NSMutableArray *_waiting;
    BOOL _working;
    /* Menu is talked to through the port it talks to in turn.  Menu keeps
       no connection of its own, and this one is what keeps the port of use
       to it: it asks for present menus only through a port it has. */
    NSPort *_port;
    NSConnection *_clientConnection;
    NSConnection *_menuConnection;
    id _menu;
    NSTimer *_timer;
    unsigned int _active;
    unsigned int _lastSerial;
}

/** programs is the folder with the helpers. */
- (id)initWithPrefix:(BTPrefix *)prefix programs:(NSString *)programs;

/**
 * NO, with what to tell, when the helpers are missing.  The program itself
 * can run without.
 */
- (BOOL)startWithError:(NSError **)error;
- (void)stop;

@end

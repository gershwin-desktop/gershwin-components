/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTPrefix.h"

@class BTMenuHelper;
@class BTMenuStream;

@protocol BTMenuHelperOwner
/** Messages (BTMenuEvent) in the order they were written. */
- (void)helper:(BTMenuHelper *)helper didSend:(NSArray *)events;
/** It ended, or broke its rules and was given up. */
- (void)helperDidEnd:(BTMenuHelper *)helper;
@end

/**
 * One of the two programs that read menus, running in the same Windows
 * folder as the program.  What it writes is read in the default mode of the
 * run loop, and in BTMenuHelperAnswerMode while an answer is waited for.
 * Whoever collects ended children collects this one too.
 */
@interface BTMenuHelper : NSObject <RunLoopEvents>
{
    id <BTMenuHelperOwner> _owner;
    BTMenuStream *_stream;
    int _input;
    int _output;
}

/** The program is not told that the helper is there: it does not count. */
- (id)initWithPrefix:(BTPrefix *)prefix program:(NSString *)path owner:(id <BTMenuHelperOwner>)owner
               error:(NSError **)error;

- (void)send:(NSString *)line;
/** Ends it; the windows get their menu bars back.  Nothing is told any more. */
- (void)end;

@end

extern NSString * const BTMenuHelperAnswerMode;

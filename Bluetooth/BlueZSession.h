/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* One interactive bluetoothctl, kept running so that its agent can answer
   the questions a pairing asks. Commands are written to it; what it prints
   is read on a thread of its own and handed out one line at a time, with
   colors and prompt redraws removed. Its agent prompts end without a
   newline, as they wait for the answer on the same line, so a pending
   tail that is a known prompt is handed out as a line too.

   Not thread safe: one caller (the backend's queue) writes and reads. */
@interface BlueZSession : NSObject
{
    NSString *toolPath;
    NSTask *task;
    NSFileHandle *input;
    NSCondition *condition;
    NSMutableArray *lines;
    BOOL ended;
}

- (id)initWithToolPath:(NSString *)path;

- (BOOL)start;
- (void)send:(NSString *)line;

/* The next line, waiting at most timeout seconds; nil when none came or
   the session ended (see -hasEnded). */
- (NSString *)nextLineWithin:(NSTimeInterval)timeout;

/* Waits for a line containing one of the texts and returns that line; nil
   on timeout or end. Lines before it are dropped. */
- (NSString *)waitForLineContaining:(NSArray *)texts within:(NSTimeInterval)timeout;

- (BOOL)hasEnded;

/* Ends bluetoothctl's input, so it quits and its agent is unregistered,
   which makes BlueZ cancel a request still waiting for an answer. */
- (void)close;

/* Whether a line that has not ended yet is one of the agent's prompts. */
+ (BOOL)isPromptText:(NSString *)text;

@end

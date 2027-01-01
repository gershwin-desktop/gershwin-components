/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/**
 * Puts files where only the administrator of the computer may.  The password
 * is asked for once, at the beginning, so that nobody has to wait for the end
 * of a long download to enter it.  One process keeps the right until this
 * object is ended or gone.
 */
@interface BTAdministrator : NSObject
{
    NSTask *_task;
    NSFileHandle *_requests;
    NSFileHandle *_answers;
}

/**
 * Waits until the password was entered.  Nil when it was not, or when this
 * person may not administer the computer.  sudo is the path of that program.
 */
- (id)initWithSudo:(NSString *)sudo;

/**
 * Moves a file or folder there, in the place of what is there, belonging to
 * the administrator and readable for everyone.  Never leaves half of it.
 */
- (BOOL)moveItemAtPath:(NSString *)path toPath:(NSString *)destination error:(NSError **)error;
- (void)end;

@end

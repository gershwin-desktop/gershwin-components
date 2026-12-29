/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/*
 * The users with hasPassword set on every record that has a passwordHash
 * and removed from every other, so programs that only need to know
 * whether an account has a password (the Users pane) can rely on one key.
 */
NSDictionary *DSUsersWithPasswordMarks(NSDictionary *users);

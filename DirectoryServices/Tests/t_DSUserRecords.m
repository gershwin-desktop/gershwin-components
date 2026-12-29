/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* hasPassword as dscli writes it into Users.plist on every save. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DSUserRecords.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("DSUserRecords")

    NSDictionary *users = @{
        @"jane": @{@"uid": @1001, @"passwordHash": @"$6$s$jane"},
        @"admin": @{@"uid": @5000, @"noPassword": @YES, @"hasPassword": @YES},
        @"empty": @{@"uid": @1002, @"passwordHash": @""},
        @"junk": @"not a record"
    };
    NSDictionary *marked = DSUsersWithPasswordMarks(users);

    PASS_EQUAL(marked[@"jane"][@"hasPassword"], @YES,
               "an account with a hash has hasPassword");
    PASS_EQUAL(marked[@"jane"][@"passwordHash"], @"$6$s$jane",
               "the hash itself is kept");
    PASS(marked[@"admin"][@"hasPassword"] == nil,
         "a stale hasPassword goes when the hash is gone");
    PASS_EQUAL(marked[@"admin"][@"noPassword"], @YES, "noPassword is kept");
    PASS(marked[@"empty"][@"hasPassword"] == nil,
         "an empty hash is no password");
    PASS_EQUAL(marked[@"junk"], @"not a record",
               "what is not a record is left alone");
    PASS([marked count] == [users count], "no account is lost");

    END_SET("DSUserRecords")

    [pool release];
    return 0;
}

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DSUserRecords.h"

NSDictionary *DSUsersWithPasswordMarks(NSDictionary *users)
{
    NSMutableDictionary *marked = [NSMutableDictionary dictionary];
    for (NSString *name in users) {
        id record = users[name];
        if (![record isKindOfClass:[NSDictionary class]]) {
            marked[name] = record;
            continue;
        }
        NSMutableDictionary *user = [NSMutableDictionary dictionaryWithDictionary:record];
        id hash = user[@"passwordHash"];
        if ([hash isKindOfClass:[NSString class]] && [hash length] > 0) {
            user[@"hasPassword"] = @YES;
        } else {
            [user removeObjectForKey:@"hasPassword"];
        }
        marked[name] = user;
    }
    return marked;
}

/*
 * Copyright (c) 2026 Gershwin
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "CLMConstants.h"

static NSArray<NSDictionary *> *CLMRepositoryEntries(void)
{
    static NSArray<NSDictionary *> *entries = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *path = [[NSBundle mainBundle] pathForResource:@"Repositories"
                                                         ofType:@"plist"];
        entries = [NSArray arrayWithContentsOfFile:path];
    });
    return entries;
}

NSArray<NSString *> *CLMAvailableRepositories(void)
{
    NSMutableArray *urls = [NSMutableArray array];
    for (NSDictionary *entry in CLMRepositoryEntries()) {
        [urls addObject:[NSString stringWithFormat:
            @"https://api.github.com/repos/%@/releases", entry[@"Repository"]]];
    }
    return urls;
}

NSArray<NSString *> *CLMAvailableRepositoryNames(void)
{
    NSMutableArray *names = [NSMutableArray array];
    for (NSDictionary *entry in CLMRepositoryEntries()) {
        [names addObject:NSLocalizedString(entry[@"Name"], @"")];
    }
    return names;
}

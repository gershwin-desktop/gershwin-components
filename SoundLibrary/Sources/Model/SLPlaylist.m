/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPlaylist.h"
#import "SLSmartRules.h"

@implementation SLPlaylist

- (instancetype)init
{
    self = [super init];
    if (self) {
        _trackIDs = [NSMutableArray array];
        _extraProperties = [NSMutableDictionary dictionary];
    }
    return self;
}

- (BOOL)isSmart
{
    return _smartRules != nil || _foreignSmart;
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<SLPlaylist %ld %@ (%lu)>", (long)_playlistID, _name,
                                      (unsigned long)[_trackIDs count]];
}

@end

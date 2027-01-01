/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "IAISORoute.h"

@implementation IAISORoute

- (void)dealloc
{
    [_fileSystems release];
    [super dealloc];
}

+ (instancetype)routeFromCheckOutput:(NSString *)output
{
    IAISORoute *route = [[[self alloc] init] autorelease];
    NSString *state = nil;

    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"ISO_ROUTE:"]) {
            state = [line substringFromIndex:[@"ISO_ROUTE:" length]];
        } else if ([line hasPrefix:@"FILE_SYSTEMS:"]) {
            NSString *list = [line substringFromIndex:[@"FILE_SYSTEMS:" length]];
            route->_fileSystems = [[list componentsSeparatedByString:@" "] copy];
        }
    }

    route->_state = IAISORouteUnsupported;
    if ([state isEqualToString:@"not-live"]) {
        route->_state = IAISORouteNotLive;
    } else if ([state isEqualToString:@"bios"]) {
        route->_state = IAISORouteBIOS;
    } else if ([state isEqualToString:@"available"]
               && [[route->_fileSystems firstObject] length] > 0) {
        route->_state = IAISORouteAvailable;
    }
    return route;
}

- (IAISORouteState)state
{
    return _state;
}

- (NSArray *)fileSystems
{
    return _fileSystems;
}

@end

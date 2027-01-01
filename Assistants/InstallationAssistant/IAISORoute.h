/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Whether this system can make a disk that starts from its ISO file. */
typedef enum {
    /* The running system cannot make one; nothing is offered. */
    IAISORouteUnsupported,
    /* It could, but only a live system has an ISO file to write. */
    IAISORouteNotLive,
    /* The loader on the disk is for UEFI; this computer was not started so. */
    IAISORouteBIOS,
    IAISORouteAvailable
} IAISORouteState;

@interface IAISORoute : NSObject
{
    IAISORouteState _state;
    NSArray *_fileSystems;
}

/* From the answer of "installer-ISO.sh --check". */
+ (instancetype)routeFromCheckOutput:(NSString *)output;

- (IAISORouteState)state;
/* What the disk's data partition can be formatted with, the default first. */
- (NSArray *)fileSystems;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DUWorkspaceNotifier.h"

static NSNotificationCenter *gWorkspaceCenter = nil;
static id gWorkspaceSender = nil;

@implementation DUWorkspaceNotifier

+ (void)setWorkspaceNotificationCenter:(NSNotificationCenter *)center
                                sender:(id)sender
{
    @synchronized(self) {
        gWorkspaceCenter = center;
        gWorkspaceSender = sender;
    }
}

+ (void)postUnmountNotification:(NSString *)name
                     mountPoint:(NSString *)mountPoint
{
    NSNotificationCenter *center = nil;
    id sender = nil;
    @synchronized(self) {
        center = gWorkspaceCenter;
        sender = gWorkspaceSender;
    }
    if (center == nil || mountPoint.length == 0) {
        return;
    }
    [center postNotificationName:name
                          object:sender
                        userInfo:@{ @"NSDevicePath" : mountPoint }];
}

@end

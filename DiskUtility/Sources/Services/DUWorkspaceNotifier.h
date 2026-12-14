/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

// Where Disk Utility announces its unmounts and ejects. The desktop
// (Workspace) reports a volume that disappears unannounced as "removed
// without being properly ejected"; the app hands in NSWorkspace's
// notification center and the workspace as sender, which reaches every
// application. Unset (tools, tests without it), nothing is posted.
@interface DUWorkspaceNotifier : NSObject

+ (void)setWorkspaceNotificationCenter:(NSNotificationCenter *)center
                                sender:(id)sender;

// Posts name (NSWorkspaceWillUnmountNotification or ...DidUnmount...)
// with userInfo NSDevicePath = mountPoint on that center.
+ (void)postUnmountNotification:(NSString *)name
                     mountPoint:(NSString *)mountPoint;

@end

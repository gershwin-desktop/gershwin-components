/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STWorkspace.h"
#import <AppKit/AppKit.h>

/*
 * Workspace registers its services connection under its own name, and
 * the root object there forwards to the application delegate, which
 * answers -selectFile:inFileViewerRootedAtPath:.  The method is declared
 * here because Workspace installs no header for it; the signature must
 * match Workspace's exactly for the reply to decode.
 */
@protocol STWorkspaceRevealing <NSObject>
- (BOOL)selectFile:(NSString *)fullPath inFileViewerRootedAtPath:(NSString *)rootFullpath;
@end

BOOL STShowInWorkspace(NSString *path, NSString **reason)
{
    NSString *folder = [path stringByDeletingLastPathComponent];
    @try {
        NSDistantObject *workspace = [NSConnection rootProxyForConnectionWithRegisteredName:@"Workspace"
                                                                                       host:nil];
        if (workspace != nil) {
            /* A file manager that does not answer must cost a message,
             * not a window that hangs. */
            NSConnection *connection = [workspace connectionForProxy];
            [connection setRequestTimeout:5.0];
            [connection setReplyTimeout:5.0];
            [workspace setProtocolForProxy:@protocol(STWorkspaceRevealing)];
            if ([(id<STWorkspaceRevealing>)workspace selectFile:path inFileViewerRootedAtPath:folder]) {
                return YES;
            }
        }
    } @catch (NSException *exception) {
        /* fall through to the standard way below */
    }
    if ([[NSWorkspace sharedWorkspace] selectFile:path inFileViewerRootedAtPath:folder]) {
        return YES;
    }
    if (reason) {
        *reason = NSLocalizedString(@"The file manager is not running, or it could not show the item.",
                                    @"reveal failure");
    }
    return NO;
}

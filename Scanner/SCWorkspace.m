/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SCWorkspace.h"

/* Workspace installs no header for this; the signature has to match its own,
 * or the reply cannot be decoded. Only the single-file form is answered by
 * every Workspace. */
@protocol SCWorkspaceRevealing
- (BOOL) selectFile: (NSString *)fullPath inFileViewerRootedAtPath: (NSString *)rootFullpath;
@end

BOOL SCShowInWorkspace(NSString *serviceName, NSString *path)
{
  BOOL shown = NO;

  @try
    {
      NSDistantObject *workspace = (NSDistantObject *)
        [NSConnection rootProxyForConnectionWithRegisteredName: serviceName host: nil];

      /* A file manager that hangs must not take Scanner with it */
      [[workspace connectionForProxy] setRequestTimeout: 5.0];
      [[workspace connectionForProxy] setReplyTimeout: 5.0];
      [workspace setProtocolForProxy: @protocol(SCWorkspaceRevealing)];
      shown = [(id <SCWorkspaceRevealing>)workspace
                  selectFile: path
                  inFileViewerRootedAtPath: [path stringByDeletingLastPathComponent]];
    }
  @catch (NSException *e)
    {
      NSLog(@"Could not reach %@: %@", serviceName, e);
    }
  return shown;
}

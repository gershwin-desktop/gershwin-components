/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Folders and web pages open through the session's workspace application,
 * which knows the person's viewers and browser.  Every workspace serves
 * application:openFile: and application:openURL: over Distributed Objects
 * under the name GSWorkspaceApplication gives (Workspace by default), so
 * Menu asks that one service and nothing else.  When it does not open what
 * was asked, an alert says so and shows what it was, so the person can
 * open it by hand (Q393: never on the bar's thread). */

/* What became of a request. */
typedef NS_ENUM(NSInteger, MBWorkspaceOpenResult) {
    MBWorkspaceOpened,
    MBWorkspaceNotRunning,   /* no process serves the name */
    MBWorkspaceNoAnswer,     /* it raised, or did not answer in time */
    MBWorkspaceRefused,      /* it answered that it could not open it */
};

/* The name the workspace application serves under: setting, the value of
   GSWorkspaceApplication, when it is a plain name, else Workspace. */
NSString *MBWorkspaceServiceName(id setting);

/* Asks the service name to open target (an NSURL, or a path) and waits up
   to timeout seconds for the answer, on the calling thread. */
MBWorkspaceOpenResult MBWorkspaceAsk(NSString *name, id target, NSTimeInterval timeout);

/* The alert's headline for result: why target was not opened.  nil for
   MBWorkspaceOpened. */
NSString *MBWorkspaceFailureTitle(MBWorkspaceOpenResult result, id target);

/* What the alert shows under it: target in full, the address of a page or
   the path of a folder, so the person can open it by hand. */
NSString *MBWorkspaceTargetText(id target);

/* Opens url or the folder at path on a thread of its own and returns at
   once; on failure the alert comes up on the main thread.  The status
   items call MBWorkspaceOpenURL through a weak reference. */
void MBWorkspaceOpenURL(NSURL *url);
void MBWorkspaceOpenFolder(NSString *path);

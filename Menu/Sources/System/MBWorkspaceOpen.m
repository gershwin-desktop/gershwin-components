/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "MBWorkspaceOpen.h"

/* What a workspace application answers over Distributed Objects: both are
   NSApplication delegate methods, which GNUstep's services manager and the
   workspaces' own request services hand on. */
@protocol MBWorkspaceOpening
- (BOOL)application:(NSApplication *)application openFile:(NSString *)path;
- (BOOL)application:(NSApplication *)application openURL:(NSURL *)url;
@end

/* Menu's crash handler gives a thread an alternate signal stack, so a
   stack overflow on it is reported (QUIRKS S38); weak, since the test
   tools have none. */
extern void MBCrashHandlerPrepareThread(void) __attribute__((weak));

/* A workspace that shows an alert of its own answers only once the person
   closed it, so the wait is long; a hung one still ends it. */
static const NSTimeInterval MBWorkspaceTimeout = 30.0;

NSString *MBWorkspaceServiceName(id setting)
{
    NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:@"/ \t\n"];
    if (![setting isKindOfClass:[NSString class]] || [setting length] == 0
        || [setting rangeOfCharacterFromSet:invalid].location != NSNotFound) {
        return @"Workspace";
    }
    return setting;
}

/* Each request has a connection of its own on a receive port of its own,
   closed when it is done: a request that timed out leaves nothing behind
   that a later one could be handed, and the connections other code in Menu
   keeps to the same name are never touched. */
MBWorkspaceOpenResult MBWorkspaceAsk(NSString *name, id target, NSTimeInterval timeout)
{
    NSPort *sendPort = [[NSPortNameServer systemDefaultPortNameServer] portForName:name onHost:@""];
    if (sendPort == nil) {
        return MBWorkspaceNotRunning;
    }
    NSConnection *connection = [[NSConnection alloc] initWithReceivePort:[NSPort port]
                                                                sendPort:sendPort];
    MBWorkspaceOpenResult result;
    @try {
        [connection setRequestTimeout:timeout];
        [connection setReplyTimeout:timeout];
        id proxy = [connection rootProxy];
        if (proxy == nil) {
            result = MBWorkspaceNotRunning;
        } else {
            [proxy setProtocolForProxy:@protocol(MBWorkspaceOpening)];
            BOOL opened;
            if ([target isKindOfClass:[NSURL class]]) {
                opened = [(id<MBWorkspaceOpening>)proxy application:nil openURL:target];
            } else {
                opened = [(id<MBWorkspaceOpening>)proxy application:nil openFile:target];
            }
            result = opened ? MBWorkspaceOpened : MBWorkspaceRefused;
        }
    } @catch (NSException *exception) {
        NSLog(@"Menu: %@ did not open %@: %@", name, target, [exception reason]);
        result = MBWorkspaceNoAnswer;
    }
    [connection invalidate];
    return result;
}

NSString *MBWorkspaceTargetText(id target)
{
    return [target isKindOfClass:[NSURL class]] ? [target absoluteString] : target;
}

/* One line each: the alert keeps its height, and a headline on two lines
   leaves the address under it no room. */
NSString *MBWorkspaceFailureTitle(MBWorkspaceOpenResult result, id target)
{
    switch (result) {
        case MBWorkspaceOpened:
            return nil;
        case MBWorkspaceNotRunning:
            return NSLocalizedString(@"The Workspace is not running.", nil);
        case MBWorkspaceNoAnswer:
            return NSLocalizedString(@"The Workspace did not answer.", nil);
        case MBWorkspaceRefused:
            break;
    }
    return [target isKindOfClass:[NSURL class]]
        ? NSLocalizedString(@"The Workspace could not open this page.", nil)
        : NSLocalizedString(@"The Workspace could not open this folder.", nil);
}

/* The alert, on the main thread.  A page gets Copy Address: its address is
   what the person needs to open it elsewhere, such as the login page of a
   captive portal. */
static void MBWorkspaceShowFailure(MBWorkspaceOpenResult result, id target)
{
    NSString *title = MBWorkspaceFailureTitle(result, target);
    NSString *text = MBWorkspaceTargetText(target);
    BOOL page = [target isKindOfClass:[NSURL class]];
    dispatch_async(dispatch_get_main_queue(), ^{
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:title];
        [alert setInformativeText:text];
        [alert addButtonWithTitle:NSLocalizedString(@"OK", nil)];
        if (page) {
            [alert addButtonWithTitle:NSLocalizedString(@"Copy Address", nil)];
        }
        [NSApp activateIgnoringOtherApps:YES];
        if ([alert runModal] == NSAlertSecondButtonReturn) {
            NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
            [pasteboard declareTypes:@[ NSStringPboardType ] owner:nil];
            [pasteboard setString:text forType:NSStringPboardType];
        }
    });
}

static void MBWorkspaceOpen(id target)
{
    NSString *name = MBWorkspaceServiceName(
        [[NSUserDefaults standardUserDefaults] objectForKey:@"GSWorkspaceApplication"]);
    [NSThread detachNewThreadWithBlock:^{
        if (MBCrashHandlerPrepareThread != NULL) {
            MBCrashHandlerPrepareThread();
        }
        MBWorkspaceOpenResult result = MBWorkspaceAsk(name, target, MBWorkspaceTimeout);
        if (result != MBWorkspaceOpened) {
            MBWorkspaceShowFailure(result, target);
        }
    }];
}

void MBWorkspaceOpenURL(NSURL *url)
{
    if (url != nil) {
        MBWorkspaceOpen(url);
    }
}

void MBWorkspaceOpenFolder(NSString *path)
{
    if ([path length] > 0) {
        MBWorkspaceOpen(path);
    }
}

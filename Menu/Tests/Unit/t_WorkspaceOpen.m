/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Folders and pages opened through the workspace application: the name
   asked, what a stand-in workspace is sent and what each of its answers
   becomes (opened, refused, raised, too slow, not running), and that the
   alert's message names the page or folder in full.  The stand-in serves
   under a name of the test's own, so a Workspace of the session is never
   asked.  Headless. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBWorkspaceOpen.h"

#include <unistd.h>

/* Answers as a workspace does; what it answers depends on what is asked. */
@interface StandInWorkspace : NSObject
{
@public
    NSMutableArray *asked;
}
@end

@implementation StandInWorkspace

- (id)init
{
    if ((self = [super init]) != nil) {
        asked = [NSMutableArray new];
    }
    return self;
}

- (BOOL)answer:(NSString *)what
{
    @synchronized (self) {
        [asked addObject:what];
    }
    if ([what hasSuffix:@"refuse"]) {
        return NO;
    }
    if ([what hasSuffix:@"raise"]) {
        [NSException raise:NSInvalidArgumentException format:@"cannot open %@", what];
    }
    if ([what hasSuffix:@"slow"]) {
        sleep(3);
    }
    return YES;
}

- (BOOL)application:(NSApplication *)application openFile:(NSString *)path
{
    return [self answer:[@"file " stringByAppendingString:path]];
}

- (BOOL)application:(NSApplication *)application openURL:(NSURL *)url
{
    return [self answer:[@"url " stringByAppendingString:[url absoluteString]]];
}

/* Serves under name on a thread of its own, as the workspace process
   serves on its own. */
- (void)serve:(NSString *)name
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSConnection *connection = [[NSConnection new] autorelease];
    [connection setRootObject:self];
    if (![connection registerName:name]) {
        NSLog(@"t_WorkspaceOpen: could not register %@", name);
    }
    [[NSRunLoop currentRunLoop] run];
    [pool release];
}

@end

static BOOL Contains(NSString *text, NSString *part)
{
    return text != nil && [text rangeOfString:part].location != NSNotFound;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("the name asked")
    PASS_EQUAL(MBWorkspaceServiceName(nil), @"Workspace", "Workspace when nothing is set");
    PASS_EQUAL(MBWorkspaceServiceName(@"WorkspaceNext"), @"WorkspaceNext",
               "the name GSWorkspaceApplication gives");
    PASS_EQUAL(MBWorkspaceServiceName(@""), @"Workspace", "an empty name is no name");
    PASS_EQUAL(MBWorkspaceServiceName(@"../bin/sh"), @"Workspace",
               "a name that is no plain name is not used");
    PASS_EQUAL(MBWorkspaceServiceName(@[ @"Workspace" ]), @"Workspace", "a value that is no name is not used");
    END_SET("the name asked")

    NSString *name = [NSString stringWithFormat:@"t_WorkspaceOpen-%d", (int)getpid()];
    StandInWorkspace *workspace = [[StandInWorkspace new] autorelease];
    [NSThread detachNewThreadSelector:@selector(serve:) toTarget:workspace withObject:name];
    for (int i = 0; i < 50 && [NSConnection connectionWithRegisteredName:name host:@""] == nil; i++) {
        usleep(100000);
    }

    NSURL *portal = [NSURL URLWithString:@"http://login.example.net/portal?ssid=Cafe&next=%2F"];

    START_SET("what the workspace is sent")
    PASS(MBWorkspaceAsk(name, portal, 5) == MBWorkspaceOpened, "a page it opens is opened");
    PASS(MBWorkspaceAsk(name, @"/tmp", 5) == MBWorkspaceOpened, "a folder it opens is opened");
    PASS([workspace->asked containsObject:[@"url " stringByAppendingString:[portal absoluteString]]],
         "a page is sent as a URL, unchanged");
    PASS([workspace->asked containsObject:@"file /tmp"], "a folder is sent as its path");
    PASS(MBWorkspaceAsk(name, @"/tmp/refuse", 5) == MBWorkspaceRefused,
         "one it answers it cannot open is refused");
    PASS(MBWorkspaceAsk(name, [NSURL URLWithString:@"http://example.net/raise"], 5)
             == MBWorkspaceNoAnswer,
         "one it raises on has no answer");
    NSDate *start = [NSDate date];
    MBWorkspaceOpenResult slow = MBWorkspaceAsk(name, @"/tmp/slow", 1);
    NSTimeInterval waited = -[start timeIntervalSinceNow];
    PASS(slow == MBWorkspaceNoAnswer, "a workspace slower than the timeout has not answered (%d)",
         (int)slow);
    PASS(waited < 2.5, "and is not waited for longer (%.1f s)", waited);
    MBWorkspaceOpenResult next = MBWorkspaceAsk(name, @"/tmp", 5);
    PASS(next == MBWorkspaceOpened, "after a timeout the next request is answered (%d)", (int)next);
    PASS(MBWorkspaceAsk(@"t_WorkspaceOpen-nobody", @"/tmp", 5) == MBWorkspaceNotRunning,
         "a name nobody serves is not running");
    END_SET("what the workspace is sent")

    START_SET("the alert")
    PASS(MBWorkspaceFailureTitle(MBWorkspaceOpened, portal) == nil, "nothing to say when it opened");
    PASS_EQUAL(MBWorkspaceTargetText(portal), @"http://login.example.net/portal?ssid=Cafe&next=%2F",
               "a page's whole address is shown, unchanged");
    PASS_EQUAL(MBWorkspaceTargetText(@"/home/a b/Documents"), @"/home/a b/Documents",
               "a folder's whole path is shown");
    NSString *title = MBWorkspaceFailureTitle(MBWorkspaceNotRunning, portal);
    PASS(Contains(title, @"not running"), "the headline says why it was not opened");
    PASS(Contains(MBWorkspaceFailureTitle(MBWorkspaceRefused, @"/x"), @"folder"),
         "a folder is called a folder");
    PASS(Contains(MBWorkspaceFailureTitle(MBWorkspaceNoAnswer, @"/x"), @"did not answer"),
         "a workspace that did not answer is told apart");
    PASS(Contains(MBWorkspaceFailureTitle(MBWorkspaceRefused, portal), @"could not open this page"),
         "and one that refused the page");
    END_SET("the alert")

    [pool release];
    return 0;
}

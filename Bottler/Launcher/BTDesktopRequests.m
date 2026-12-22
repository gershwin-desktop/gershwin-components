/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTDesktopRequests.h"

/* What Workspace is asked for here. */
@interface NSObject (BTWorkspace)
- (void)unhideAppWithPath:(NSString *)path andName:(NSString *)name;
@end

@implementation BTDesktopRequests

@synthesize handler = _handler;

- (id)initWithApplicationPath:(NSString *)path
{
    self = [super init];
    if (self != nil) {
        _applicationPath = [path copy];
    }
    return self;
}

- (void)dealloc
{
    [self stop];
    [_applicationPath release];
    [super dealloc];
}

/* Workspace looks for the name of the bundle, not of the program in it. */
- (NSString *)name
{
    return [[_applicationPath lastPathComponent] stringByDeletingPathExtension];
}

- (BOOL)start
{
    _connection = [NSConnection new];
    [_connection setRootObject:self];
    if (![_connection registerName:[self name]]) {
        [self stop];
        return NO;
    }
    return YES;
}

- (void)stop
{
    [_connection invalidate];
    [_connection release];
    _connection = nil;
}

#pragma mark - Windows

- (void)raiseWindows
{
    NSString *workspaceName = [[NSUserDefaults standardUserDefaults] stringForKey:@"GSWorkspaceApplication"];
    if (workspaceName == nil) {
        return;
    }
    @try {
        NSConnection *connection = [NSConnection connectionWithRegisteredName:workspaceName host:@""];
        [connection setRequestTimeout:2];
        [connection setReplyTimeout:2];
        /* For an application it has started and can talk to, Workspace leaves
           this to the application and would only ask here again.  For any
           other path it raises the windows with the class in the Info.plist,
           so the path is given in another spelling than Workspace keeps. */
        [(id)[connection rootProxy] unhideAppWithPath:[_applicationPath stringByAppendingString:@"/"]
                                              andName:[self name]];
    } @catch (NSException *exception) {
        fprintf(stderr, "%s: %s\n", [[self name] UTF8String], [[exception reason] UTF8String]);
    }
}

/* Workspace waits for the answer to its request, so nothing is asked of it
   before that has been sent. */
- (void)bringForwardLater
{
    [NSObject cancelPreviousPerformRequestsWithTarget:(id)_handler selector:@selector(bringForward) object:nil];
    [(id)_handler performSelector:@selector(bringForward) withObject:nil afterDelay:0];
}

- (void)activateIgnoringOtherApps:(BOOL)flag
{
    (void)flag;
    [self bringForwardLater];
}

/* Always follows an activation, which has done it. */
- (void)arrangeInFront:(id)sender
{
    (void)sender;
}

/* Hiding needs the windows, too, and Workspace has nothing to ask for it. */
- (void)hide:(id)sender
{
    (void)sender;
}

- (void)unhideWithoutActivation
{
}

- (BOOL)isHidden
{
    return NO;
}

#pragma mark - Documents

- (BOOL)application:(id)sender openFileWithoutUI:(NSString *)path
{
    (void)sender;
    return [_handler openArguments:@[@"-GSFilePath", path]];
}

- (BOOL)application:(id)sender openFile:(NSString *)path
{
    if (![self application:sender openFileWithoutUI:path]) {
        return NO;
    }
    [self bringForwardLater];
    return YES;
}

/* Not removed afterwards: when the program is done with it is unknown. */
- (BOOL)application:(id)sender openTempFile:(NSString *)path
{
    return [self application:sender openFile:path];
}

/* One start with all of them, as when files are dropped on a program in
   Windows. */
- (void)application:(id)sender openFiles:(NSArray *)paths
{
    (void)sender;
    NSMutableArray *arguments = [NSMutableArray array];
    for (NSString *path in paths) {
        [arguments addObject:@"-GSFilePath"];
        [arguments addObject:path];
    }
    if ([arguments count] > 0 && [_handler openArguments:arguments]) {
        [self bringForwardLater];
    }
}

- (BOOL)application:(id)sender openURL:(NSURL *)url
{
    (void)sender;
    if (![_handler openArguments:@[@"-GSOpenURL", [url absoluteString]]]) {
        return NO;
    }
    [self bringForwardLater];
    return YES;
}

- (BOOL)application:(id)sender printFile:(NSString *)path
{
    (void)sender;
    (void)path;
    return NO;
}

- (void)terminate:(id)sender
{
    (void)sender;
    [_handler askToQuit];
}

@end

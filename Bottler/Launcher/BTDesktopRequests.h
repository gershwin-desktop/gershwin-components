/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** What the desktop asks of a running application, seen by the launcher. */
@protocol BTDesktopRequestHandler

/**
 * Starts the program with these arguments, in the form the desktop starts
 * applications with.  NO when it is ending.
 */
- (BOOL)openArguments:(NSArray *)arguments;
/** Brings the program's windows to the front. */
- (void)bringForward;
/** Asks the program to end, which may ask about unsaved documents. */
- (void)askToQuit;

@end

/**
 * Answers the messages the desktop's own applications answer, under the
 * application's name.  Without it Workspace only brings a running
 * application to the front when a document is to be opened with it.
 */
@interface BTDesktopRequests : NSObject
{
    NSString *_applicationPath;
    id <BTDesktopRequestHandler> _handler;
    NSConnection *_connection;
}

- (id)initWithApplicationPath:(NSString *)path;

/** Not retained.  To be set before the run loop runs. */
@property (nonatomic, assign) id <BTDesktopRequestHandler> handler;

/** NO when another application has the name. */
- (BOOL)start;
- (void)stop;

/** Has Workspace raise the windows, which this program cannot see. */
- (void)raiseWindows;

/* Sent by Workspace and by NSWorkspace in every application. */
- (BOOL)application:(id)sender openFile:(NSString *)path;
- (BOOL)application:(id)sender openFileWithoutUI:(NSString *)path;
- (BOOL)application:(id)sender openTempFile:(NSString *)path;
- (void)application:(id)sender openFiles:(NSArray *)paths;
- (BOOL)application:(id)sender openURL:(NSURL *)url;
- (BOOL)application:(id)sender printFile:(NSString *)path;
- (void)activateIgnoringOtherApps:(BOOL)flag;
- (void)arrangeInFront:(id)sender;
- (void)hide:(id)sender;
- (void)unhideWithoutActivation;
- (BOOL)isHidden;
- (void)terminate:(id)sender;

@end

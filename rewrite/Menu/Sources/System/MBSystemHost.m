/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "MBSystemHost.h"
#import "MBAboutPanel.h"
#import "MBForceQuitPanel.h"
#import "MBRunningApplications.h"
#import "MBXThread.h"
#import "MBDOThread.h"
#import "MBLifecycle.h"
#import "AboutComputerInfo.h"
#import "MenuWorkspaceApplication.h"
#import "EnergyPMSet.h"

#include <errno.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/utsname.h>

/* A power command still running after this long has the system going
   down with it (Q405; ARCHITECTURE.md section 7). */
static const NSTimeInterval MBCommandBound = 8.0;

/* pmset is where powerd is the power policy (EnergyPMSet). */
static NSString *const MBPMSetPath = @"/usr/bin/pmset";

@implementation MBSystemHost
{
    BOOL _sourceSet;
}

- (void)runBlock:(void (^)(void))block
{
    block();
}

- (void)timerFired:(NSTimer *)timer
{
    void (^block)(void) = [timer userInfo];
    block();
}

- (NSString *)systemName
{
    struct utsname name;
    return uname(&name) == 0 ? [NSString stringWithUTF8String:name.sysname] : nil;
}

- (BOOL)isExecutableFileAtPath:(NSString *)path
{
    return [[NSFileManager defaultManager] isExecutableFileAtPath:path];
}

- (BOOL)fileExistsAtPath:(NSString *)path
{
    return [[NSFileManager defaultManager] fileExistsAtPath:path];
}

- (NSString *)environmentValue:(NSString *)name
{
    return [[NSProcessInfo processInfo] environment][name];
}

- (NSString *)workspaceApplicationName
{
    return MenuWorkspaceApplicationName([[NSProcessInfo processInfo] environment],
                                        [NSUserDefaults standardUserDefaults]);
}

- (int)sendSignal:(int)signal toProcess:(pid_t)pid
{
    return kill(pid, signal) == 0 ? 0 : errno;
}

- (void)afterDelay:(NSTimeInterval)delay perform:(void (^)(void))block
{
    NSTimer *timer = [NSTimer timerWithTimeInterval:delay target:self selector:@selector(timerFired:)
                                           userInfo:[block copy] repeats:NO];
    for (NSString *mode in MBRunLoopModes()) {
        [[NSRunLoop currentRunLoop] addTimer:timer forMode:mode];
    }
}

/* No wait of a length: the block runs when the run loop is back in its
   default mode, which a menu's tracking loop and a modal panel are not. */
- (void)whenMenusClosed:(void (^)(void))block
{
    [self performSelector:@selector(runBlock:) withObject:[block copy] afterDelay:0
                  inModes:@[ NSDefaultRunLoopMode ]];
}

- (void)runCommand:(NSArray *)command finished:(void (^)(BOOL ok))finished
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:command[0]];
    [task setArguments:[command subarrayWithRange:NSMakeRange(1, [command count] - 1)]];
    __block BOOL done = NO;
    __block id observer = nil;
    void (^finish)(BOOL) = ^(BOOL ok) {
        if (done) {
            return;
        }
        done = YES;
        [[NSNotificationCenter defaultCenter] removeObserver:observer];
        observer = nil;
        finished(ok);
    };
    observer = [[NSNotificationCenter defaultCenter]
        addObserverForName:NSTaskDidTerminateNotification object:task queue:nil
                usingBlock:^(NSNotification *notification) {
                    finish([task terminationStatus] == 0);
                }];
    @try {
        [task launch];
    } @catch (NSException *e) {
        NSLog(@"Menu: could not run %@: %@", command[0], [e reason]);
        finish(NO);
        return;
    }
    [self afterDelay:MBCommandBound perform:^{
        finish(YES);
    }];
}

- (void)runningApplications:(void (^)(NSArray *applications))deliver
{
    MBXThread *xThread = self.xThread;
    if (xThread == nil) {
        deliver(@[]);
        return;
    }
    [xThread perform:^(Display *display) {
        NSArray *applications = MBRunningApplicationsOnDisplay(display);
        [xThread postToMain:^{
            deliver(applications);
        }];
    }];
}

/* terminate: over the program's own Distributed Objects name, as the
   Workspace's log out does; one request after another, each within the
   thread's bound (Q403). */
- (void)askToQuit:(NSArray *)applications answered:(void (^)(NSArray *asked))answered
{
    MBDOThread *doThread = self.doThread;
    if (doThread == nil) {
        answered(@[]);
        return;
    }
    [doThread perform:^{
        NSMutableArray *asked = [NSMutableArray array];
        for (NSDictionary *application in applications) {
            NSString *name = application[@"name"];
            @try {
                id proxy = [[doThread connectionTo:name died:nil] rootProxy];
                if (proxy != nil) {
                    NSLog(@"Menu: asking %@ to quit", name);
                    [asked addObject:application];
                    [proxy terminate:nil];
                }
            } @catch (NSException *e) {
                NSLog(@"Menu: could not ask %@ to quit: %@", name, [e reason]);
            }
            [doThread dropConnectionTo:name];
        }
        void (^deliver)(void) = ^{
            answered(asked);
        };
        [self performSelectorOnMainThread:@selector(runBlock:) withObject:[deliver copy]
                            waitUntilDone:NO modes:MBRunLoopModes()];
    }];
}

- (BOOL)confirmWithTitle:(NSString *)title message:(NSString *)message
{
    return NSRunAlertPanel(title, message, title, NSLocalizedString(@"Cancel", nil), nil)
           == NSAlertDefaultReturn;
}

- (BOOL)askToKillWithTitle:(NSString *)title message:(NSString *)message
{
    return NSRunAlertPanel(title, message, NSLocalizedString(@"Kill applications", nil),
                           NSLocalizedString(@"Cancel", nil), nil)
           == NSAlertDefaultReturn;
}

- (void)reportFailure:(NSString *)text
{
    NSRunAlertPanel(NSLocalizedString(@"error", nil), text, NSLocalizedString(@"OK", nil), nil, nil);
}

- (void)showAboutPanel
{
    [[MBAboutPanel sharedPanel] showPanel:nil];
}

- (void)showForceQuitPanel
{
    MBForceQuitPanel *panel = [MBForceQuitPanel sharedPanel];
    if (!_sourceSet) {
        _sourceSet = YES;
        __weak MBSystemHost *host = self;
        panel.applicationsSource = ^(void (^deliver)(NSArray *applications)) {
            [host runningApplications:deliver];
        };
    }
    [panel showPanel:nil];
}

- (BOOL)canSleep
{
    return [EnergyPMSet isAvailable] && [EnergyPMSet systemSleepSupported];
}

/* EnergyPMSet's sleepNow waits for sudo, which may ask for the password:
   the same command started here ends on the main run loop instead (Q406). */
- (void)sleepNow
{
    NSString *sudo = AboutSudoPath();
    if (sudo == nil) {
        NSLog(@"Menu: no sudo, cannot sleep");
        return;
    }
    if (getenv("SUDO_ASKPASS") == NULL) {
        NSString *helper = @"/System/Library/Tools/SudoAskPass";
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:helper]) {
            setenv("SUDO_ASKPASS", [helper fileSystemRepresentation], 1);
        }
    }
    [self runCommand:@[ sudo, @"-A", MBPMSetPath, @"sleepnow" ] finished:^(BOOL ok) {
        if (!ok) {
            NSLog(@"Menu: pmset sleepnow did not put the system to sleep");
        }
    }];
}

@end

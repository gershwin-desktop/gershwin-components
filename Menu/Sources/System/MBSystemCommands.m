/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBSystemCommands.h"
#import "MenuPowerKey.h"

#include <signal.h>
#include <stdlib.h>

NSString *const MBPowerActionShutDown = @"shutdown";
NSString *const MBPowerActionRestart = @"restart";
NSString *const MBPowerActionLogOut = @"logout";

/* Programs get as long to quit as the Workspace's log out gives them
   (Q404), looked at every half second: a pid's end is no event Menu can
   wait for on every system. */
static const NSTimeInterval MBQuitPollInterval = 0.5;
static const NSUInteger MBQuitPolls = 60;
/* Lets programs that were sent TERM go before the command runs (Q404). */
static const NSTimeInterval MBAfterKill = 2.0;

static NSString *L(NSString *key)
{
    return NSLocalizedString(key, nil);
}

static NSString *FirstExecutable(id<MBSystemHost> host, NSArray *paths)
{
    for (NSString *path in paths) {
        if ([host isExecutableFileAtPath:path]) {
            return path;
        }
    }
    return nil;
}

static BOOL IsBSD(NSString *system)
{
    return [@[ @"FreeBSD", @"OpenBSD", @"NetBSD", @"DragonFly", @"NextBSD" ] containsObject:system];
}

NSArray *MBPowerCommand(NSString *action, id<MBSystemHost> host)
{
    if ([action isEqualToString:MBPowerActionLogOut]) {
        /* gershwin-session ends the session, and every program it
           supervises, on TERM; without it (a development run) the
           workspace application was the session's root. */
        NSString *supervisor = [host environmentValue:@"GERSHWIN_SESSION_PID"];
        NSString *kill = FirstExecutable(host, @[ @"/bin/kill", @"/usr/bin/kill" ]);
        if ([supervisor length] > 0 && kill != nil) {
            return @[ kill, @"-TERM", supervisor ];
        }
        NSString *killall = FirstExecutable(host, @[ @"/usr/bin/killall", @"/bin/killall" ]);
        NSString *workspace = [host workspaceApplicationName];
        return killall != nil && [workspace length] > 0 ? @[ killall, @"-9", workspace ] : nil;
    }
    BOOL restart = [action isEqualToString:MBPowerActionRestart];
    NSString *system = [host systemName];
    if ([system isEqualToString:@"Linux"]) {
        /* elogind gives loginctl without systemd; only a machine systemd
           booted takes systemctl (Q400). */
        if ([host fileExistsAtPath:@"/run/systemd/system"]) {
            NSString *systemctl = FirstExecutable(host, @[ @"/bin/systemctl", @"/usr/bin/systemctl" ]);
            if (systemctl != nil) {
                return @[ systemctl, restart ? @"reboot" : @"poweroff" ];
            }
        }
        /* The login script makes these setuid root for the user. */
        NSString *tool = FirstExecutable(host, restart ? @[ @"/sbin/reboot", @"/usr/sbin/reboot" ]
                                                       : @[ @"/sbin/poweroff", @"/usr/sbin/poweroff" ]);
        return tool != nil ? @[ tool ] : nil;
    }
    if (IsBSD(system)) {
        NSString *shutdown = FirstExecutable(host, @[ @"/sbin/shutdown", @"/usr/sbin/shutdown" ]);
        return shutdown != nil ? @[ shutdown, restart ? @"-r" : @"-p", @"now" ] : nil;
    }
    return nil;
}

@implementation MBSystemCommands
{
    MenuPowerKeyPhase _powerKeyPhase;
    /* A long-press check of an earlier press must not end a later one
       early. */
    NSUInteger _pressGeneration;
    BOOL _canSleepKnown;
    BOOL _canSleep;
}

+ (instancetype)shared
{
    static MBSystemCommands *shared = nil;
    if (shared == nil) {
        shared = [[MBSystemCommands alloc] init];
    }
    return shared;
}

+ (BOOL)performCommand:(NSString *)command
{
    return [[self shared] performCommand:command];
}

- (BOOL)canSleep
{
    /* Asking runs ioreg; the answer does not change while Menu runs. */
    if (!_canSleepKnown) {
        _canSleep = [self.host canSleep];
        _canSleepKnown = (self.host != nil);
    }
    return _canSleep;
}

- (BOOL)performCommand:(NSString *)command
{
    id<MBSystemHost> host = self.host;
    if ([command isEqualToString:@"about"]) {
        [host showAboutPanel];
    } else if ([command isEqualToString:@"forceQuit"]) {
        [host showForceQuitPanel];
    } else if ([command isEqualToString:@"sleep"]) {
        /* No confirmation: sleeping loses nothing. */
        if ([self canSleep]) {
            [host sleepNow];
        }
    } else if ([command isEqualToString:@"restart"]) {
        [self confirm:MBPowerActionRestart];
    } else if ([command isEqualToString:@"shutDown"]) {
        [self confirm:MBPowerActionShutDown];
    } else if ([command isEqualToString:@"logOut"]) {
        [self confirm:MBPowerActionLogOut];
    } else {
        return NO;
    }
    return YES;
}

static NSString *ActionTitle(NSString *action)
{
    if ([action isEqualToString:MBPowerActionRestart]) {
        return L(@"Restart");
    }
    if ([action isEqualToString:MBPowerActionShutDown]) {
        return L(@"Shut Down");
    }
    return L(@"Log Out");
}

- (void)confirm:(NSString *)action
{
    NSString *message;
    if ([action isEqualToString:MBPowerActionRestart]) {
        message = L(@"Are you sure you want to quit\nall applications and restart now?");
    } else if ([action isEqualToString:MBPowerActionShutDown]) {
        message = L(@"Are you sure you want to quit\nall applications and shut down now?");
    } else {
        message = L(@"Are you sure you want to quit\nall applications and log out now?");
    }
    id<MBSystemHost> host = self.host;
    [host whenMenusClosed:^{
        if ([host confirmWithTitle:ActionTitle(action) message:message]) {
            [self beginPowerAction:action];
        } else {
            NSLog(@"Menu: %@ cancelled", action);
        }
    }];
}

#pragma mark - The power key

- (void)powerKeyEvent:(MenuPowerKeyEvent)event generation:(NSUInteger)generation
{
    if (event == MenuPowerKeyHeldLongEnough && generation != _pressGeneration) {
        return;
    }
    switch (MenuPowerKeyStep(&_powerKeyPhase, event)) {
    case MenuPowerKeyDoNothing:
        break;
    case MenuPowerKeyStartTiming: {
        NSUInteger press = ++_pressGeneration;
        [self.host afterDelay:MenuPowerKeyLongPress perform:^{
            [self powerKeyEvent:MenuPowerKeyHeldLongEnough generation:press];
        }];
        break;
    }
    case MenuPowerKeyAskToShutDown:
        _pressGeneration++;
        [self confirm:MBPowerActionShutDown];
        break;
    case MenuPowerKeyShutDown:
        NSLog(@"Menu: the power key was held, shutting down");
        [self beginPowerAction:MBPowerActionShutDown];
        break;
    }
}

- (void)powerKeyPressed
{
    [self powerKeyEvent:MenuPowerKeyPressed generation:0];
}

- (void)powerKeyReleased
{
    [self powerKeyEvent:MenuPowerKeyReleased generation:0];
}

#pragma mark - The power actions

/* gershwin-session's protocol (Q402): USR1 pauses its restarting of the
   programs it supervises, USR2 resumes it.  A program that quits for the
   power action must not come back; if the action does not happen, the
   session goes on and they must come back again. */
- (void)signalSupervisor:(int)signal
{
    long pid = strtol([[self.host environmentValue:@"GERSHWIN_SESSION_PID"] UTF8String] ?: "", NULL, 10);
    if (pid > 0) {
        [self.host sendSignal:signal toProcess:(pid_t)pid];
    }
}

- (void)abandon:(NSString *)action failure:(NSString *)failure
{
    [self signalSupervisor:SIGUSR2];
    _powerActionRunning = NO;
    if (failure != nil) {
        [self.host reportFailure:failure];
    } else {
        NSLog(@"Menu: %@ cancelled, programs still running", action);
    }
}

- (void)beginPowerAction:(NSString *)action
{
    if (_powerActionRunning) {
        return;
    }
    _powerActionRunning = YES;
    /* Up front for every action, even with no program open: the supervisor
       must not revive Workspace or the window manager during the
       system's own teardown. */
    [self signalSupervisor:SIGUSR1];
    NSString *ownName = [[NSProcessInfo processInfo] processName];
    [self.host runningApplications:^(NSArray *applications) {
        /* Menu stays until the command runs (for log out, until it told
           the supervisor), so its own process name is left out. */
        NSMutableArray *others = [NSMutableArray array];
        for (NSDictionary *application in applications) {
            NSString *name = application[@"name"];
            if (![name isEqualToString:ownName] && ![name isEqualToString:@"Menu"]) {
                [others addObject:application];
            }
        }
        if ([others count] == 0) {
            [self runPowerCommand:action];
            return;
        }
        [self.host askToQuit:others answered:^(NSArray *asked) {
            if ([asked count] == 0) {
                [self runPowerCommand:action];
            } else {
                [self waitFor:asked action:action pollsLeft:MBQuitPolls];
            }
        }];
    }];
}

- (void)waitFor:(NSArray *)applications action:(NSString *)action pollsLeft:(NSUInteger)polls
{
    NSMutableArray *remaining = [NSMutableArray array];
    for (NSDictionary *application in applications) {
        pid_t pid = (pid_t)[application[@"pid"] intValue];
        if (pid > 0 && [self.host sendSignal:0 toProcess:pid] == 0) {
            [remaining addObject:application];
        }
    }
    if ([remaining count] == 0) {
        [self runPowerCommand:action];
    } else if (polls == 0) {
        [self offerToKill:remaining action:action];
    } else {
        [self.host afterDelay:MBQuitPollInterval perform:^{
            [self waitFor:remaining action:action pollsLeft:polls - 1];
        }];
    }
}

/* As the Workspace's log out does (Q404): the action must not happen while
   a program still runs, unless the user says to kill it. */
- (void)offerToKill:(NSArray *)applications action:(NSString *)action
{
    NSArray *names = [applications valueForKey:@"name"];
    NSString *message = [NSString stringWithFormat:@"%@\n%@\n%@",
                            L(@"The following applications:"),
                            [names componentsJoinedByString:@", "],
                            L(@"refuse to terminate.")];
    if (![self.host askToKillWithTitle:ActionTitle(action) message:message]) {
        [self abandon:action failure:nil];
        return;
    }
    for (NSDictionary *application in applications) {
        pid_t pid = (pid_t)[application[@"pid"] intValue];
        if (pid > 0) {
            NSLog(@"Menu: killing %@ (pid %d)", application[@"name"], (int)pid);
            [self.host sendSignal:SIGTERM toProcess:pid];
        }
    }
    [self.host afterDelay:MBAfterKill perform:^{
        [self runPowerCommand:action];
    }];
}

- (void)runPowerCommand:(NSString *)action
{
    NSString *failure;
    if ([action isEqualToString:MBPowerActionShutDown]) {
        failure = L(@"Failed to shut down the computer.");
    } else if ([action isEqualToString:MBPowerActionRestart]) {
        failure = L(@"Failed to restart the computer.");
    } else {
        failure = L(@"Failed to log out.");
    }
    NSArray *command = MBPowerCommand(action, self.host);
    if (command == nil) {
        NSLog(@"Menu: no command for %@ on this system", action);
        [self abandon:action failure:failure];
        return;
    }
    NSLog(@"Menu: running %@", [command componentsJoinedByString:@" "]);
    [self.host runCommand:command finished:^(BOOL ok) {
        if (!ok) {
            [self abandon:action failure:failure];
        }
    }];
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SystemActions.h"
#import "EnergyPMSet.h"
#import "RunningApplicationList.h"
#import "MenuWorkspaceApplication.h"

#import <AppKit/AppKit.h>
#import <dispatch/dispatch.h>
#import <signal.h>
#import <stdlib.h>
#import <sys/utsname.h>

/* How long to wait for applications to terminate gracefully before offering
 * to kill them, matching the Workspace's logout countdown. */
#define POWER_APP_TERMINATE_TIMEOUT 30.0

/* Operating systems that carry the BSD shutdown(8) command syntax. */
static BOOL SystemActionsIsBSD(NSString *system)
{
    static NSSet *bsdSet = nil;
    if (bsdSet == nil) {
        bsdSet = [[NSSet alloc] initWithObjects:
            @"FreeBSD", @"OpenBSD", @"NetBSD", @"DragonFly", @"NextBSD", nil];
    }
    return [bsdSet containsObject:system];
}

/* Whether the running Linux was booted by systemd.  Linux without systemd
 * (e.g. Devuan with sysvinit/OpenRC) must use the traditional commands, even
 * though elogind may still provide loginctl. */
static BOOL SystemActionsIsSystemd(void)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:@"/run/systemd/system"]) {
        return YES;
    }
    return NO;
}

/* Returns the first existing executable among the given absolute paths. */
static NSString *SystemActionsExecutable(NSArray *paths)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *path in paths) {
        if ([fm isExecutableFileAtPath:path]) {
            return path;
        }
    }
    return nil;
}

@implementation SystemActions

/* The system name as reported by uname(2), e.g. "Linux", "FreeBSD". */
+ (NSString *)unameSystemName
{
    struct utsname name;
    if (uname(&name) == 0) {
        return [NSString stringWithUTF8String:name.sysname];
    }
    return nil;
}

/* Shut down / power off.  systemd Linux uses systemctl poweroff (polkit grants
 * a logged-in user the right), traditional Linux uses poweroff which the
 * Gershwin login script makes setuid root so regular users may run it, and the
 * BSDs use shutdown -p now (requires root or the operator/_shutdown group). */
+ (NSArray *)shutdownCommand
{
    NSString *system = [self unameSystemName];
    if ([system isEqualToString:@"Linux"]) {
        if (SystemActionsIsSystemd()) {
            NSString *systemctl = SystemActionsExecutable(@[@"/bin/systemctl",
                                                            @"/usr/bin/systemctl"]);
            if (systemctl) return @[systemctl, @"poweroff"];
        }
        NSString *poweroff = SystemActionsExecutable(@[@"/sbin/poweroff",
                                                       @"/usr/sbin/poweroff"]);
        if (poweroff) return @[poweroff];
    } else if (SystemActionsIsBSD(system)) {
        NSString *shutdown = SystemActionsExecutable(@[@"/sbin/shutdown",
                                                       @"/usr/sbin/shutdown"]);
        if (shutdown) return @[shutdown, @"-p", @"now"];
    }
    return nil;
}

/* Restart / reboot.  See shutdownCommand for the per-OS reasoning. */
+ (NSArray *)restartCommand
{
    NSString *system = [self unameSystemName];
    if ([system isEqualToString:@"Linux"]) {
        if (SystemActionsIsSystemd()) {
            NSString *systemctl = SystemActionsExecutable(@[@"/bin/systemctl",
                                                            @"/usr/bin/systemctl"]);
            if (systemctl) return @[systemctl, @"reboot"];
        }
        NSString *reboot = SystemActionsExecutable(@[@"/sbin/reboot",
                                                     @"/usr/sbin/reboot"]);
        if (reboot) return @[reboot];
    } else if (SystemActionsIsBSD(system)) {
        NSString *shutdown = SystemActionsExecutable(@[@"/sbin/shutdown",
                                                       @"/usr/sbin/shutdown"]);
        if (shutdown) return @[shutdown, @"-r", @"now"];
    }
    return nil;
}

+ (BOOL)canSleep
{
    return [EnergyPMSet isAvailable] && [EnergyPMSet systemSleepSupported];
}

+ (void)executeSleep
{
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        if (![EnergyPMSet sleepNow]) {
            NSLog(@"SystemActions: pmset sleepnow did not put the system to sleep");
        }
    });
}

/* Log out.  The current session is supervised by gershwin-session, so this
 * logs the user out by asking that supervisor to end the session (SIGTERM).
 * The supervisor then terminates all supervised apps (the workspace
 * application, Menu, WindowManager) and exits, making the display manager
 * return to the login screen on every supported operating system.
 *
 * When Menu did not start under a session supervisor (e.g. a development
 * run), we fall back to terminating the workspace application (Workspace,
 * or the one the user picked, see MenuWorkspaceApplication.h), which used
 * to be the session root before the supervisor existed. */
+ (NSArray *)logoutCommand
{
    const char *sessionPidC = getenv("GERSHWIN_SESSION_PID");
    if (sessionPidC && strlen(sessionPidC) > 0) {
        NSString *kill = SystemActionsExecutable(@[@"/bin/kill", @"/usr/bin/kill"]);
        if (kill) {
            return @[kill, @"-TERM", [NSString stringWithUTF8String:sessionPidC]];
        }
    }
    /* Fallback: terminate the workspace application directly, ending the
       session. */
    NSString *killall = SystemActionsExecutable(@[@"/usr/bin/killall", @"/bin/killall"]);
    if (killall) {
        return @[killall, @"-9",
                 MenuWorkspaceApplicationName([[NSProcessInfo processInfo] environment],
                                              [NSUserDefaults standardUserDefaults])];
    }
    return nil;
}

/* Runs the command on a background queue so the menu bar keeps responding,
 * and reports failure on the main thread if it could not be executed. */
+ (void)executeCommand:(NSArray *)command failureText:(NSString *)failureText
{
    NSLog(@"SystemActions: Executing command: %@", [command componentsJoinedByString:@" "]);
    if (!command) {
        NSLog(@"SystemActions: No command available for: %@", failureText);
        [self enableSessionAutoRestart];
        [self reportFailure:failureText];
        return;
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        /* A block queued on a background queue runs on a thread of the
           dispatch library's own, and such a thread has no autorelease pool:
           without one here, everything autoreleased while doing this work is
           held until the process ends. */
        @autoreleasepool {
            BOOL ok = [self runCommand:command];
            if (!ok) {
                /* The session goes on: let the supervisor bring back the
                   apps it restarts again (Workspace was asked to quit
                   before the command ran, and would stay away). */
                [self enableSessionAutoRestart];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self reportFailure:failureText];
                });
            }
        }
    });
}

/* The pid of the session supervisor this Menu belongs to, exported by
 * gershwin-session.  Zero if we are not running under a session supervisor
 * (e.g. a development run). */
+ (pid_t)sessionSupervisorPid
{
    const char *pidC = getenv("GERSHWIN_SESSION_PID");
    if (pidC && *pidC) {
        return (pid_t)strtol(pidC, NULL, 10);
    }
    return 0;
}

/* Ask the session supervisor to stop restarting apps.  During a power
 * action we terminate the supervised apps ourselves; if the supervisor
 * resurrected them the shutdown would never complete. */
+ (void)disableSessionAutoRestart
{
    pid_t pid = [self sessionSupervisorPid];
    if (pid > 0) {
        NSLog(@"SystemActions: Pausing session supervisor auto restart (pid %d).", (int)pid);
        kill(pid, SIGUSR1);
    }
}

/* Ask the session supervisor to resume restarting apps; called when a
 * power action is cancelled and the session is to continue running. */
+ (void)enableSessionAutoRestart
{
    pid_t pid = [self sessionSupervisorPid];
    if (pid > 0) {
        NSLog(@"SystemActions: Resuming session supervisor auto restart (pid %d).", (int)pid);
        kill(pid, SIGUSR2);
    }
}

/* Launches the task and waits briefly.  A command that is still running after
 * the timeout is treated as success because the system is going down. */
+ (BOOL)runCommand:(NSArray *)command
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:[command objectAtIndex:0]];
    if ([command count] > 1) {
        [task setArguments:[command subarrayWithRange:NSMakeRange(1, [command count] - 1)]];
    }
    @try {
        [task launch];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:8.0];
        while ([task isRunning] && [deadline timeIntervalSinceNow] > 0) {
            [NSThread sleepForTimeInterval:0.1];
        }
        if ([task isRunning]) {
            return YES;
        }
        return ([task terminationStatus] == 0);
    } @catch (NSException *e) {
        return NO;
    }
}

+ (void)reportFailure:(NSString *)text
{
    if ([text length] == 0) return;
    NSRunAlertPanel(NSLocalizedString(@"error", nil), text,
                    NSLocalizedString(@"OK", nil), nil, nil);
}

+ (void)executeShutdown
{
    [self beginPowerAction:@"shutdown"];
}

+ (void)executeRestart
{
    [self beginPowerAction:@"restart"];
}

+ (void)executeLogout
{
    [self beginPowerAction:@"logout"];
}

#pragma mark - Graceful application termination

/* Before running the actual system command we ask the running GNUstep
 * applications to terminate gracefully (over their Distributed Objects
 * connection), like the Workspace does, so that unsaved work is not lost
 * when the system goes down.  Only then is the single per-OS command run. */
+ (void)beginPowerAction:(NSString *)action
{
    /* The session supervisor (gershwin-session) restarts Workspace, Menu and
       WindowManager whenever they exit.  Before any power action we tell it to
       stop doing that, so a supervised app that exits while we are shutting
       the session down is not brought back to life.  This must happen up front
       for every action - even when no other applications are open - otherwise
       the supervisor could resurrect a supervised app during the OS teardown
       of a restart or shutdown. */
    [self disableSessionAutoRestart];

    NSArray *apps = [self runningGNUstepApplicationsForAction:action];
    if ([apps count] == 0) {
        [self executePowerCommandForAction:action];
        return;
    }

    NSLog(@"SystemActions: Gracefully terminating %lu application(s) before %@",
          (unsigned long)[apps count], action);
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            /* Only GNUstep applications (those with a reachable DO service) are
               actually asked to quit and waited on; other window owners such as
               GTK/Electron apps are left to the OS shutdown. */
            NSMutableArray *requested = [NSMutableArray array];
            for (NSDictionary *app in apps) {
                if ([self requestGracefulTermination:app]) {
                    [requested addObject:app];
                }
            }
            if ([requested count] == 0) {
                [self executePowerCommandForAction:action];
                return;
            }

            NSArray *remaining = [self waitForApplicationsToExit:requested
                                                         timeout:POWER_APP_TERMINATE_TIMEOUT];
            if ([remaining count] > 0) {
                /* If the user refuses to kill the stubborn applications, abort the
                   whole power action - the shutdown/restart/logout must not happen
                   while an application is still running. */
                __block BOOL proceed = NO;
                dispatch_sync(dispatch_get_main_queue(), ^{
                    proceed = [self askToKillApplications:remaining action:action];
                });
                if (proceed) {
                    for (NSDictionary *app in remaining) {
                        [self killApplication:app];
                    }
                    [NSThread sleepForTimeInterval:2.0];
                    [self executePowerCommandForAction:action];
                } else {
                    NSLog(@"SystemActions: User cancelled %@ - applications still running, not executing", action);
                    /* The session is staying up, so let the supervisor restart
                       applications again. */
                    [self enableSessionAutoRestart];
                }
            } else {
                [self executePowerCommandForAction:action];
            }
        }
    });
}

/* Discovers the running applications that own visible windows and returns
 * name/pid pairs.  Only Menu is excluded: it must stay alive until the OS
 * power command has been launched (and, for logout, until it has signalled
 * the session supervisor to end the session).  Every other GNUstep app
 * including the supervised Workspace and WindowManager is returned so it can
 * be asked to quit gracefully; their supervisor's auto restart has already
 * been disabled by the caller. */
+ (NSArray *)runningGNUstepApplicationsForAction:(NSString *)action
{
    (void)action;
    NSMutableDictionary *apps = [NSMutableDictionary dictionary]; /* name -> pid */
    for (NSDictionary *app in [RunningApplicationList applicationsOwningWindows]) {
        [apps setObject:[app objectForKey:@"pid"] forKey:[app objectForKey:@"name"]];
    }

    /* Never terminate ourselves - Menu must stay alive until the OS power
       command has actually been launched (and, for logout, until it has asked
       the supervisor to end the session). */
    [apps removeObjectForKey:[[NSProcessInfo processInfo] processName]];
    [apps removeObjectForKey:@"Menu"];

    /* Workspace, WindowManager and the other supervised apps are no longer
       shielded from graceful termination here.  Because we disabled the
       supervisor's auto restart at the start of the power action, asking them
       to quit over DO is safe: if they exit, the supervisor will not bring
       them back.  This lets them save state (and, for logout, end the session
       cleanly) instead of being raw-SIGTERM'd by the supervisor later. */

    NSMutableArray *result = [NSMutableArray array];
    for (NSString *name in apps) {
        [result addObject:[NSDictionary dictionaryWithObjectsAndKeys:
            name, @"name",
            [apps objectForKey:name], @"pid", nil]];
    }
    return result;
}

/* Asks a GNUstep application to quit gracefully by sending terminate: over
 * its Distributed Objects connection (the same mechanism the Workspace uses).
 * Returns YES if the application's DO service was reachable, i.e. it is a
 * GNUstep application that we actually asked to quit. */
+ (BOOL)requestGracefulTermination:(NSDictionary *)app
{
    NSString *name = [app objectForKey:@"name"];
    @try {
        id proxy = [NSConnection rootProxyForConnectionWithRegisteredName:name
                                                                      host:@""];
        if (proxy) {
            NSConnection *conn = [proxy connectionForProxy];
            [conn setRequestTimeout:3.0];
            NSLog(@"SystemActions: Asking %@ to quit gracefully", name);
            [proxy terminate:nil];
            return YES;
        }
    } @catch (NSException *e) {
        NSLog(@"SystemActions: Could not ask %@ to quit gracefully: %@", name, e);
    }
    return NO;
}

/* Polls the process ids until they have exited or the timeout has elapsed.
 * Returns the applications that are still running. */
+ (NSArray *)waitForApplicationsToExit:(NSArray *)apps timeout:(NSTimeInterval)timeout
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
    NSMutableArray *remaining = [NSMutableArray arrayWithArray:apps];
    while ([remaining count] > 0 && [deadline timeIntervalSinceNow] > 0) {
        for (NSDictionary *app in [remaining copy]) {
            pid_t pid = (pid_t)[[app objectForKey:@"pid"] intValue];
            if (pid > 0 && kill(pid, 0) != 0) {
                [remaining removeObject:app];
            }
        }
        if ([remaining count] > 0) {
            [NSThread sleepForTimeInterval:0.5];
        }
    }
    return remaining;
}

/* Asks whether the applications that refuse to terminate should be killed,
 * mirroring the Workspace's dialog.  Runs on the main thread. */
+ (BOOL)askToKillApplications:(NSArray *)apps action:(NSString *)action
{
    NSMutableString *names = [NSMutableString string];
    for (NSDictionary *app in apps) {
        if ([names length] > 0) [names appendString:@", "];
        [names appendString:[app objectForKey:@"name"]];
    }

    NSString *title = NSLocalizedString(@"Log Out", nil);
    if ([action isEqualToString:@"restart"]) title = NSLocalizedString(@"Restart", nil);
    else if ([action isEqualToString:@"shutdown"]) title = NSLocalizedString(@"Shut Down", nil);

    NSString *msg = [NSString stringWithFormat:@"%@\n%@\n%@",
        NSLocalizedString(@"The following applications:", nil),
        names,
        NSLocalizedString(@"refuse to terminate.", nil)];

    return NSRunAlertPanel(title, msg,
                           NSLocalizedString(@"Kill applications", nil),
                           NSLocalizedString(@"Cancel", nil), nil);
}

+ (void)killApplication:(NSDictionary *)app
{
    pid_t pid = (pid_t)[[app objectForKey:@"pid"] intValue];
    if (pid > 0) {
        NSLog(@"SystemActions: Killing %@ (pid %d)", [app objectForKey:@"name"], (int)pid);
        kill(pid, SIGTERM);
    }
}

+ (void)executePowerCommandForAction:(NSString *)action
{
    if ([action isEqualToString:@"shutdown"]) {
        [self executeCommand:[self shutdownCommand]
                failureText:NSLocalizedString(@"Failed to shut down the computer.", nil)];
    } else if ([action isEqualToString:@"restart"]) {
        [self executeCommand:[self restartCommand]
                failureText:NSLocalizedString(@"Failed to restart the computer.", nil)];
    } else {
        [self executeCommand:[self logoutCommand]
                failureText:NSLocalizedString(@"Failed to log out.", nil)];
    }
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The system commands (Q395, Q400-Q407): which command each system gets,
   the confirmation after the menu closed, the session supervisor paused and
   resumed, programs asked to quit and offered to be killed, a failing or
   missing command, Sleep, and the power key's short and long press.  A
   stand-in host answers for the system: nothing is run, signalled or shut
   down.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBSystemCommands.h"
#import "MenuPowerKey.h"

#include <errno.h>
#include <signal.h>

/* The signals the supervisor is sent, as the host records them; the
   numbers differ between systems (USR1 is 10 on Linux, 30 on the BSDs). */
static NSString *Paused(void)
{
    return [NSString stringWithFormat:@"%d 4242", SIGUSR1];
}

static NSString *Resumed(void)
{
    return [NSString stringWithFormat:@"%d 4242", SIGUSR2];
}

@interface StandIn : NSObject <MBSystemHost>
{
@public
    NSString *system;
    NSMutableSet *executables;
    NSMutableSet *files;
    NSMutableDictionary *environment;
    NSString *workspace;
    NSMutableArray *signals;
    NSMutableSet *alive;
    NSMutableArray *commands;
    BOOL commandSucceeds;
    BOOL commandAnswers;
    NSArray *applications;
    NSMutableSet *gnustep;
    BOOL quitWhenAsked;
    NSMutableArray *askedToQuit;
    NSMutableArray *timers;
    NSMutableArray *delays;
    NSMutableArray *deferred;
    BOOL confirmAnswer;
    NSMutableArray *confirmations;
    BOOL killAnswer;
    NSMutableArray *killQuestions;
    NSMutableArray *failures;
    int aboutShown;
    int forceQuitShown;
    BOOL sleepWorks;
    int canSleepAsked;
    int slept;
}
@end

@implementation StandIn
- (id)init
{
    self = [super init];
    system = @"Linux";
    executables = [NSMutableSet new];
    files = [NSMutableSet new];
    environment = [NSMutableDictionary new];
    workspace = @"Workspace";
    signals = [NSMutableArray new];
    alive = [NSMutableSet new];
    commands = [NSMutableArray new];
    commandSucceeds = YES;
    commandAnswers = YES;
    applications = [NSArray new];
    gnustep = [NSMutableSet new];
    quitWhenAsked = YES;
    askedToQuit = [NSMutableArray new];
    timers = [NSMutableArray new];
    delays = [NSMutableArray new];
    deferred = [NSMutableArray new];
    confirmAnswer = YES;
    confirmations = [NSMutableArray new];
    killAnswer = YES;
    killQuestions = [NSMutableArray new];
    failures = [NSMutableArray new];
    return self;
}
- (NSString *)systemName { return system; }
- (BOOL)isExecutableFileAtPath:(NSString *)path { return [executables containsObject:path]; }
- (BOOL)fileExistsAtPath:(NSString *)path { return [files containsObject:path]; }
- (NSString *)environmentValue:(NSString *)name { return [environment objectForKey:name]; }
- (NSString *)workspaceApplicationName { return workspace; }
- (int)sendSignal:(int)signal toProcess:(pid_t)pid
{
    NSNumber *number = [NSNumber numberWithInt:pid];
    if (signal == 0) {
        return [alive containsObject:number] ? 0 : ESRCH;
    }
    [signals addObject:[NSString stringWithFormat:@"%d %d", signal, (int)pid]];
    if (signal == SIGTERM) {
        [alive removeObject:number];
    }
    return 0;
}
- (void)runCommand:(NSArray *)command finished:(void (^)(BOOL))finished
{
    [commands addObject:command];
    if (commandAnswers) {
        finished(commandSucceeds);
    }
}
- (void)runningApplications:(void (^)(NSArray *))deliver { deliver(applications); }
- (void)askToQuit:(NSArray *)list answered:(void (^)(NSArray *))answered
{
    NSMutableArray *asked = [NSMutableArray array];
    for (NSDictionary *application in list) {
        [askedToQuit addObject:[application objectForKey:@"name"]];
        if ([gnustep containsObject:[application objectForKey:@"name"]]) {
            [asked addObject:application];
            if (quitWhenAsked) {
                [alive removeObject:[application objectForKey:@"pid"]];
            }
        }
    }
    answered(asked);
}
- (void)afterDelay:(NSTimeInterval)delay perform:(void (^)(void))block
{
    id copy = [block copy];
    [timers addObject:copy];
    [copy release];
    [delays addObject:[NSNumber numberWithDouble:delay]];
}
- (void)whenMenusClosed:(void (^)(void))block
{
    id copy = [block copy];
    [deferred addObject:copy];
    [copy release];
}
- (BOOL)confirmWithTitle:(NSString *)title message:(NSString *)message
{
    [confirmations addObject:[NSArray arrayWithObjects:title, message, nil]];
    return confirmAnswer;
}
- (BOOL)askToKillWithTitle:(NSString *)title message:(NSString *)message
{
    [killQuestions addObject:[NSArray arrayWithObjects:title, message, nil]];
    return killAnswer;
}
- (void)reportFailure:(NSString *)text { [failures addObject:text]; }
- (void)showAboutPanel { aboutShown++; }
- (void)showForceQuitPanel { forceQuitShown++; }
- (BOOL)canSleep { canSleepAsked++; return sleepWorks; }
- (void)sleepNow { slept++; }

/* Runs the timer due first; NO when none was pending. */
- (BOOL)fireTimer
{
    if ([timers count] == 0) {
        return NO;
    }
    void (^block)(void) = [[timers objectAtIndex:0] retain];
    [timers removeObjectAtIndex:0];
    [delays removeObjectAtIndex:0];
    block();
    [block release];
    return YES;
}
- (void)runDeferred
{
    while ([deferred count] > 0) {
        void (^block)(void) = [[deferred objectAtIndex:0] retain];
        [deferred removeObjectAtIndex:0];
        block();
        [block release];
    }
}
@end

static StandIn *NewHost(void)
{
    StandIn *host = [[StandIn new] autorelease];
    [host->environment setObject:@"4242" forKey:@"GERSHWIN_SESSION_PID"];
    [host->executables addObjectsFromArray:[NSArray arrayWithObjects:@"/usr/bin/systemctl",
        @"/sbin/poweroff", @"/sbin/reboot", @"/bin/kill", @"/usr/bin/killall",
        @"/sbin/shutdown", nil]];
    return host;
}

static MBSystemCommands *NewCommands(StandIn *host)
{
    MBSystemCommands *commands = [[MBSystemCommands new] autorelease];
    commands.host = host;
    return commands;
}

static NSDictionary *App(NSString *name, int pid)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:name, @"name",
            [NSNumber numberWithInt:pid], @"pid", nil];
}

static NSString *Joined(NSArray *command)
{
    return command == nil ? @"(none)" : [command componentsJoinedByString:@" "];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    StandIn *host;
    MBSystemCommands *commands;

    START_SET("the commands of the system menu");
    host = NewHost();
    commands = NewCommands(host);
    PASS([commands performCommand:@"about"] && host->aboutShown == 1,
         "about opens About This Computer");
    PASS([commands performCommand:@"forceQuit"] && host->forceQuitShown == 1,
         "forceQuit opens the Force Quit panel");
    PASS([commands performCommand:@"sleep"] && host->slept == 0,
         "sleep is known, and does nothing where the machine cannot sleep");
    PASS(![commands performCommand:@"search"] && ![commands performCommand:@"preferences"]
         && ![commands performCommand:@"bogus"] && ![commands performCommand:nil],
         "names handled elsewhere (search, preferences) and unknown names give NO");
    PASS([commands performCommand:@"restart"] && [commands performCommand:@"shutDown"]
         && [commands performCommand:@"logOut"], "the power commands are known");
    StandIn *sleeper = NewHost();
    sleeper->sleepWorks = YES;
    MBSystemCommands *sleeping = NewCommands(sleeper);
    PASS(sleeping.canSleep && [sleeping performCommand:@"sleep"] && sleeper->slept == 1
         && [sleeper->confirmations count] == 0, "sleep sleeps at once, without asking");
    [sleeping performCommand:@"sleep"];
    PASS(sleeper->canSleepAsked == 1, "whether it can sleep is asked once (Q406)");
    END_SET("the commands of the system menu");

    START_SET("the command per system (Q400, Q401)");
    StandIn *system = NewHost();
    [system->files addObject:@"/run/systemd/system"];
    PASS_EQUAL(Joined(MBPowerCommand(MBPowerActionShutDown, system)), @"/usr/bin/systemctl poweroff",
               "a Linux booted by systemd powers off with systemctl");
    PASS_EQUAL(Joined(MBPowerCommand(MBPowerActionRestart, system)), @"/usr/bin/systemctl reboot",
               "and reboots with it");
    [system->files removeAllObjects];
    PASS_EQUAL(Joined(MBPowerCommand(MBPowerActionShutDown, system)), @"/sbin/poweroff",
               "a Linux without systemd (elogind may be there) uses poweroff");
    PASS_EQUAL(Joined(MBPowerCommand(MBPowerActionRestart, system)), @"/sbin/reboot",
               "and reboot");
    [system->executables removeObject:@"/sbin/reboot"];
    [system->executables addObject:@"/usr/sbin/reboot"];
    PASS_EQUAL(Joined(MBPowerCommand(MBPowerActionRestart, system)), @"/usr/sbin/reboot",
               "found in /usr/sbin as well");
    NSArray *bsds = [NSArray arrayWithObjects:@"FreeBSD", @"OpenBSD", @"NetBSD", @"DragonFly",
                     @"NextBSD", nil];
    BOOL allBSD = YES;
    for (NSString *name in bsds) {
        system->system = name;
        allBSD = allBSD
            && [Joined(MBPowerCommand(MBPowerActionShutDown, system)) isEqual:@"/sbin/shutdown -p now"]
            && [Joined(MBPowerCommand(MBPowerActionRestart, system)) isEqual:@"/sbin/shutdown -r now"];
    }
    PASS(allBSD, "the BSDs use shutdown -p now and shutdown -r now");
    system->system = @"Plan9";
    PASS(MBPowerCommand(MBPowerActionShutDown, system) == nil, "an unknown system has no command");
    system->system = @"Linux";
    PASS_EQUAL(Joined(MBPowerCommand(MBPowerActionLogOut, system)), @"/bin/kill -TERM 4242",
               "log out sends TERM to the session supervisor");
    [system->environment removeAllObjects];
    PASS_EQUAL(Joined(MBPowerCommand(MBPowerActionLogOut, system)), @"/usr/bin/killall -9 Workspace",
               "without a supervisor Workspace is stopped");
    system->workspace = @"WorkspaceNext";
    PASS_EQUAL(Joined(MBPowerCommand(MBPowerActionLogOut, system)), @"/usr/bin/killall -9 WorkspaceNext",
               "a session that runs WorkspaceNext stops WorkspaceNext");
    system->workspace = @"Workspace";
    [system->executables removeAllObjects];
    PASS(MBPowerCommand(MBPowerActionShutDown, system) == nil
         && MBPowerCommand(MBPowerActionLogOut, system) == nil,
         "nothing executable, no command");
    END_SET("the command per system (Q400, Q401)");

    START_SET("the confirmation (Q395)");
    host = NewHost();
    commands = NewCommands(host);
    [commands performCommand:@"shutDown"];
    PASS([host->confirmations count] == 0 && [host->deferred count] == 1,
         "the dialog waits until the menu has closed");
    host->confirmAnswer = NO;
    [host runDeferred];
    PASS([host->confirmations count] == 1
         && [[[host->confirmations objectAtIndex:0] objectAtIndex:0] isEqual:@"Shut Down"]
         && [[[host->confirmations objectAtIndex:0] objectAtIndex:1]
                isEqual:@"Are you sure you want to quit\nall applications and shut down now?"],
         "then asks with the Shut Down title and words");
    PASS([host->signals count] == 0 && [host->commands count] == 0 && !commands.powerActionRunning,
         "Cancel does nothing at all");
    host->confirmAnswer = YES;
    [commands performCommand:@"restart"];
    [host runDeferred];
    PASS([[[host->confirmations lastObject] objectAtIndex:0] isEqual:@"Restart"]
         && [Joined([host->commands lastObject]) isEqual:@"/sbin/reboot"],
         "restart asks as Restart and reboots");
    host = NewHost();
    commands = NewCommands(host);
    [commands performCommand:@"logOut"];
    [host runDeferred];
    PASS([[[host->confirmations lastObject] objectAtIndex:1]
             isEqual:@"Are you sure you want to quit\nall applications and log out now?"]
         && [Joined([host->commands lastObject]) isEqual:@"/bin/kill -TERM 4242"],
         "log out asks as Log Out and ends the session");
    END_SET("the confirmation (Q395)");

    START_SET("the session supervisor (Q402) and the command (Q405)");
    host = NewHost();
    commands = NewCommands(host);
    [commands beginPowerAction:MBPowerActionShutDown];
    PASS([host->signals isEqual:[NSArray arrayWithObject:Paused()]]
         && [Joined([host->commands lastObject]) isEqual:@"/sbin/poweroff"],
         "restarts are paused (USR1) even with no program open, then the command runs");
    PASS(commands.powerActionRunning && [host->failures count] == 0,
         "a command that worked leaves the session to end");
    [commands beginPowerAction:MBPowerActionRestart];
    PASS([host->commands count] == 1, "a second action is not started meanwhile");

    host = NewHost();
    host->commandSucceeds = NO;
    commands = NewCommands(host);
    [commands beginPowerAction:MBPowerActionShutDown];
    PASS(([host->signals isEqual:[NSArray arrayWithObjects:Paused(), Resumed(), nil]]),
         "a failing command resumes the restarts (USR2)");
    PASS([host->failures isEqual:[NSArray arrayWithObject:@"Failed to shut down the computer."]]
         && !commands.powerActionRunning, "and says so");

    host = NewHost();
    host->system = @"Plan9";
    commands = NewCommands(host);
    [commands beginPowerAction:MBPowerActionRestart];
    PASS([host->commands count] == 0
         && [host->failures isEqual:[NSArray arrayWithObject:@"Failed to restart the computer."]]
         && [[host->signals lastObject] isEqual:Resumed()],
         "no command for the system: resumed and reported");

    host = NewHost();
    [host->environment removeAllObjects];
    commands = NewCommands(host);
    [commands beginPowerAction:MBPowerActionShutDown];
    PASS([host->signals count] == 0 && [host->commands count] == 1,
         "without a supervisor no one is signalled");
    END_SET("the session supervisor (Q402) and the command (Q405)");

    START_SET("programs asked to quit (Q403, Q404)");
    host = NewHost();
    host->applications = [NSArray arrayWithObjects:App(@"TextEdit", 101), App(@"Menu", 102),
                          App([[NSProcessInfo processInfo] processName], 103), App(@"Terminal", 104),
                          App(@"chromium", 105), nil];
    [host->gnustep addObjectsFromArray:[NSArray arrayWithObjects:@"TextEdit", @"Terminal", nil]];
    [host->alive addObjectsFromArray:[NSArray arrayWithObjects:[NSNumber numberWithInt:101],
        [NSNumber numberWithInt:104], [NSNumber numberWithInt:105], nil]];
    commands = NewCommands(host);
    [commands beginPowerAction:MBPowerActionShutDown];
    PASS(([host->askedToQuit isEqual:[NSArray arrayWithObjects:@"TextEdit", @"Terminal", @"chromium", nil]]),
         "every program but Menu itself is asked");
    PASS([host->commands count] == 1, "the asked ones quit: the command runs");

    host = NewHost();
    host->applications = [NSArray arrayWithObjects:App(@"chromium", 105), nil];
    [host->alive addObject:[NSNumber numberWithInt:105]];
    commands = NewCommands(host);
    [commands beginPowerAction:MBPowerActionShutDown];
    PASS([host->commands count] == 1 && [host->timers count] == 0,
         "programs that cannot be asked are left to the system");

    host = NewHost();
    host->applications = [NSArray arrayWithObjects:App(@"TextEdit", 101), App(@"Terminal", 104), nil];
    [host->gnustep addObjectsFromArray:[NSArray arrayWithObjects:@"TextEdit", @"Terminal", nil]];
    [host->alive addObjectsFromArray:[NSArray arrayWithObjects:[NSNumber numberWithInt:101],
        [NSNumber numberWithInt:104], nil]];
    host->quitWhenAsked = NO;
    host->killAnswer = NO;
    commands = NewCommands(host);
    [commands beginPowerAction:MBPowerActionLogOut];
    PASS([host->commands count] == 0 && [host->timers count] == 1
         && [[host->delays objectAtIndex:0] doubleValue] == 0.5,
         "programs that have not quit are looked at again every 0.5 s");
    int polls = 0;
    while ([host->killQuestions count] == 0 && [host fireTimer]) {
        polls++;
    }
    PASS(polls == 60, "for 30 s");
    PASS([[[host->killQuestions objectAtIndex:0] objectAtIndex:0] isEqual:@"Log Out"]
         && [[[host->killQuestions objectAtIndex:0] objectAtIndex:1]
                isEqual:@"The following applications:\nTextEdit, Terminal\nrefuse to terminate."],
         "then the user is asked about the ones still running, by name");
    PASS([host->commands count] == 0 && [[host->signals lastObject] isEqual:Resumed()]
         && !commands.powerActionRunning, "Cancel ends the action and resumes the restarts");

    host->killAnswer = YES;
    [host->killQuestions removeAllObjects];
    [host->signals removeAllObjects];
    [commands beginPowerAction:MBPowerActionLogOut];
    while ([host->killQuestions count] == 0 && [host fireTimer]) {
    }
    PASS(([host->signals isEqual:[NSArray arrayWithObjects:Paused(), @"15 101", @"15 104", nil]]),
         "Kill sends TERM to each");
    PASS([host->commands count] == 0 && [host->timers count] == 1
         && [[host->delays objectAtIndex:0] doubleValue] == 2.0, "and waits 2 s");
    [host fireTimer];
    PASS([Joined([host->commands lastObject]) isEqual:@"/bin/kill -TERM 4242"],
         "before the command runs");

    host = NewHost();
    host->applications = [NSArray arrayWithObjects:App(@"TextEdit", 101), nil];
    [host->gnustep addObject:@"TextEdit"];
    [host->alive addObject:[NSNumber numberWithInt:101]];
    host->quitWhenAsked = NO;
    commands = NewCommands(host);
    [commands beginPowerAction:MBPowerActionRestart];
    [host fireTimer];
    [host fireTimer];
    [host->alive removeAllObjects];
    [host fireTimer];
    PASS([host->commands count] == 1 && [host->killQuestions count] == 0,
         "a program that quits late lets the command run without asking");
    END_SET("programs asked to quit (Q403, Q404)");

    START_SET("the power key (Q396, Q407)");
    host = NewHost();
    commands = NewCommands(host);
    [commands powerKeyPressed];
    PASS([host->timers count] == 1 && [[host->delays objectAtIndex:0] doubleValue] == MenuPowerKeyLongPress
         && MenuPowerKeyLongPress == 5.0, "a press is timed for 5 s");
    [commands powerKeyPressed];
    PASS([host->timers count] == 1, "the same press seen by X and the input device counts once");
    [commands powerKeyReleased];
    [commands powerKeyReleased];
    PASS([host->deferred count] == 1, "a short press asks, once");
    [host runDeferred];
    PASS([[[host->confirmations lastObject] objectAtIndex:0] isEqual:@"Shut Down"]
         && [host->commands count] == 1, "whether to shut down");

    host = NewHost();
    commands = NewCommands(host);
    [commands powerKeyPressed];
    [host fireTimer];
    PASS([host->confirmations count] == 0 && [host->deferred count] == 0
         && [Joined([host->commands lastObject]) isEqual:@"/sbin/poweroff"],
         "held for 5 s it shuts down without asking");
    [commands powerKeyReleased];
    PASS([host->deferred count] == 0 && [host->commands count] == 1,
         "and the release after that asks nothing");

    host = NewHost();
    commands = NewCommands(host);
    [commands powerKeyPressed];
    [commands powerKeyReleased];
    [commands powerKeyPressed];
    [host fireTimer];
    PASS([host->commands count] == 0, "the first press's 5 s do not end a second press early");
    [host fireTimer];
    PASS([host->commands count] == 1, "the second press's own 5 s do");
    END_SET("the power key (Q396, Q407)");

    [pool release];
    return 0;
}

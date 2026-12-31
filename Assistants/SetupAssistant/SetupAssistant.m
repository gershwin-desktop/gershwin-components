/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GSAssistantFramework.h>
#import <KeyboardManager.h>
#import "StreamPlayer.h"
#import "SAWelcomeRules.h"
#import "SetupAssistantSteps.h"
#include <pwd.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#pragma mark - The root run

/* The account sudo was run for: the one whose password is set. It comes
 * from sudo itself, never from the request, so the root run cannot be
 * made to change another account. */
static NSString *SAInvokingUser(void)
{
    const char *sudoUid = getenv("SUDO_UID");
    uid_t uid = getuid();
    if (sudoUid != NULL && *sudoUid != '\0') {
        char *end = NULL;
        long value = strtol(sudoUid, &end, 10);
        if (end == NULL || *end != '\0' || value < 0) {
            return nil;
        }
        uid = (uid_t)value;
    }
    struct passwd *pw = getpwuid(uid);
    return pw ? [NSString stringWithUTF8String:pw->pw_name] : nil;
}

/* nil on success, else what the command said. */
static NSString *SARunCommand(NSArray *command, NSString *input)
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:[command objectAtIndex:0]];
    [task setArguments:[command subarrayWithRange:NSMakeRange(1, [command count] - 1)]];
    NSPipe *inPipe = [NSPipe pipe];
    NSPipe *outPipe = [NSPipe pipe];
    [task setStandardInput:inPipe];
    [task setStandardOutput:outPipe];
    [task setStandardError:outPipe];
    @try {
        [task launch];
    } @catch (NSException *exception) {
        return [exception reason];
    }
    if (input != nil) {
        [[inPipe fileHandleForWriting] writeData:[[input stringByAppendingString:@"\n"]
                                                     dataUsingEncoding:NSUTF8StringEncoding]];
    }
    [[inPipe fileHandleForWriting] closeFile];
    NSData *data = [[outPipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    if ([task terminationStatus] == 0) {
        return nil;
    }
    NSString *message = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    message = [message stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [message length] > 0 ? message
                                : [NSString stringWithFormat:@"%@ failed.", [[command objectAtIndex:0] lastPathComponent]];
}

/* Carries out the request on standard input. Prints "done NAME" for each
 * step that worked and the reason for each that did not, and goes on with
 * the others, so one failure does not undo what the user chose elsewhere. */
static int SAApplyMain(void)
{
    @autoreleasepool {
        if (geteuid() != 0) {
            fprintf(stderr, "Setup Assistant must save these settings as root.\n");
            return 2;
        }
        NSData *data = [[NSFileHandle fileHandleWithStandardInput] readDataToEndOfFile];
        id request = [NSPropertyListSerialization propertyListWithData:data
                                                               options:NSPropertyListImmutable
                                                                format:NULL
                                                                 error:NULL];
        NSString *user = SAInvokingUser();
        NSArray *steps = SARootSteps(request, user);
        if (steps == nil) {
            fprintf(stderr, "Setup Assistant received settings it does not understand.\n");
            return 2;
        }
        printf("%s\n", [SARootBeginLine UTF8String]);
        fflush(stdout);
        int status = 0;
        for (NSDictionary *step in steps) {
            NSString *name = [step objectForKey:@"name"];
            NSString *error = nil;
            if ([name isEqualToString:@"keyboard"]) {
                KeyboardManager *keyboard = [[KeyboardManager alloc] init];
                [keyboard chooseLayout:[step objectForKey:@"layout"] variant:[step objectForKey:@"variant"]];
                if (![keyboard persistConfiguration]) {
                    error = [keyboard lastError] ? [keyboard lastError] : @"The keyboard layout could not be saved.";
                }
            } else if ([name isEqualToString:@"time-zone"]) {
                error = SAInstallTimeZone([step objectForKey:@"zone"], @"/");
            } else {
                error = SARunCommand([step objectForKey:@"command"], [step objectForKey:@"input"]);
            }
            if (error == nil) {
                printf("done %s\n", [name UTF8String]);
            } else {
                printf("%s\n", [error UTF8String]);
                status = 1;
            }
            fflush(stdout);
        }
        return status;
    }
}

#pragma mark - The window

@interface SetupAssistantAppDelegate : NSObject <NSApplicationDelegate, GSAssistantWindowDelegate>
@property (strong, nonatomic) GSAssistantWindow *assistant;
@property (copy, nonatomic) NSString *markerPath;
@end

@implementation SetupAssistantAppDelegate
{
    BOOL _done;
    StreamPlayer *_welcomeMusic;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    /* The window is seen for a moment before the music sets in. */
    [NSTimer scheduledTimerWithTimeInterval:2.0
                                     target:self
                                   selector:@selector(playWelcomeMusic:)
                                   userInfo:nil
                                    repeats:NO];
}

/* The greeting turns to the next page by itself as the music ends. A
 * computer without the music file or sound output keeps the greeting
 * until Continue is clicked. */
- (void)playWelcomeMusic:(NSTimer *)timer
{
    NSString *support = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                             NSSystemDomainMask, YES) firstObject];
    NSString *path = [support stringByAppendingPathComponent:@"SetupAssistant/Welcome.opus"];
    /* Decoded with FFmpeg: the system's sound file library may be built
     * without Opus. */
    _welcomeMusic = [[StreamPlayer alloc] init];
    NSError *error = nil;
    if (![_welcomeMusic openURL:path error:&error] || ![_welcomeMusic hasAudioDevice]) {
        NSLog(@"Setup Assistant cannot play %@: %@", path,
              error ? [error localizedDescription] : @"no sound output");
        [_welcomeMusic close];
        return;
    }
    [_welcomeMusic play];
    NSTimeInterval delay = SAWelcomeAdvanceDelay([_welcomeMusic duration]);
    if (delay > 0.0) {
        /* Default mode only: the page must not turn under the quit alert. */
        [NSTimer scheduledTimerWithTimeInterval:delay
                                         target:self
                                       selector:@selector(leaveGreeting:)
                                       userInfo:nil
                                        repeats:NO];
    }
}

/* Whoever already clicked Continue is not moved on a second time. */
- (void)leaveGreeting:(NSTimer *)timer
{
    if ([self.assistant currentStepIndex] == 0) {
        [self.assistant continueFromCurrentStep];
    }
}

/* Seen once is enough: the session does not start it again, whether the
 * user went through to the end or quit. */
- (void)rememberSeen
{
    _done = YES;
    NSString *directory = [self.markerPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    [[NSData data] writeToFile:self.markerPath atomically:YES];
}

/* Leaving before the end asks first, since the account keeps no password
 * and Remote Login stays as it is. */
- (BOOL)confirmQuit
{
    if (_done || [[self.assistant currentStep] isKindOfClass:[SAThankYouStep class]]) {
        return YES;
    }
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText:NSLocalizedString(@"Are you sure you want to quit Setup Assistant?", @"")];
    [alert setInformativeText:NSLocalizedString(@"Setup Assistant does not open again by itself. You can open it later from the Utilities folder, and turn off Remote Login in Sharing preferences.", @"")];
    [alert addButtonWithTitle:NSLocalizedString(@"Quit", @"")];
    [alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")];
    [alert setAlertStyle:NSWarningAlertStyle];
    return [alert runModal] == NSAlertFirstButtonReturn;
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender
{
    if (![self confirmQuit]) {
        return NSTerminateCancel;
    }
    [self rememberSeen];
    return NSTerminateNow;
}

/* The close button; closing the window then quits. */
- (BOOL)assistantWindowShouldClose:(GSAssistantWindow *)window
{
    if (![self confirmQuit]) {
        return NO;
    }
    [self rememberSeen];
    return YES;
}

/* Go on the last page, or Quit on an error page. */
- (void)assistantWindowDidFinish:(GSAssistantWindow *)window
{
    [self rememberSeen];
}

@end

/* sshd as the Sharing pane sees it; without the helper nothing is said
 * about Remote Login. */
static BOOL SARemoteLoginRunning(void)
{
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:SASharingHelper]) {
        return NO;
    }
    NSTask *task = [[NSTask alloc] init];
    NSPipe *output = [NSPipe pipe];
    [task setLaunchPath:SASharingHelper];
    [task setArguments:@[@"ssh-status"]];
    [task setStandardOutput:output];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    } @catch (NSException *exception) {
        return NO;
    }
    NSData *data = [[output fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return [[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
               isEqualToString:@"running"];
}

int main(int argc, const char *argv[])
{
    if (argc == 2 && strcmp(argv[1], [SAApplyArgument UTF8String]) == 0) {
        return SAApplyMain();
    }
    @autoreleasepool {
        NSDictionary *users = [NSDictionary dictionaryWithContentsOfFile:SALocalUsersPath];
        NSString *user = NSUserName();
        const char *home = getenv("HOME");
        NSString *marker = SAWelcomeMarkerPath(home ? [NSString stringWithUTF8String:home] : NSHomeDirectory());
        BOOL atLogin = [[NSUserDefaults standardUserDefaults] boolForKey:
                           [SAStartedAtLoginArgument substringFromIndex:1]];
        if (atLogin) {
            BOOL seen = [[NSFileManager defaultManager] fileExistsAtPath:marker];
            if (!SAWelcomeNeededAtLogin(users, user, seen)) {
                /* Nothing to greet: an account that was set up already
                 * is not asked at every login. */
                if (!seen) {
                    [[NSFileManager defaultManager] createDirectoryAtPath:[marker stringByDeletingLastPathComponent]
                                              withIntermediateDirectories:YES
                                                               attributes:nil
                                                                    error:NULL];
                    [[NSData data] writeToFile:marker atomically:YES];
                }
                return 0;
            }
        }

        [NSApplication sharedApplication];
        SetupAssistantAppDelegate *delegate = [[SetupAssistantAppDelegate alloc] init];
        delegate.markerPath = marker;
        [NSApp setDelegate:delegate];

        SASettings *settings = [[SASettings alloc] init];
        settings.accountName = user;
        settings.accountDisplayName = SAAccountDisplayName(users, user);
        settings.accountHasNoPassword = SAAccountHasNoPassword(users, user)
            && [[NSFileManager defaultManager] isExecutableFileAtPath:SADirectoryTool];
        settings.remoteLoginRunning = SARemoteLoginRunning();

        /* Only the pages that have something to ask on this computer. */
        NSMutableArray *steps = [NSMutableArray array];
        [steps addObject:[[SAWelcomeStep alloc] initWithSettings:settings]];
        [steps addObject:[[SALanguageStep alloc] initWithSettings:settings]];
        SATimeZoneStep *timeZone = [[SATimeZoneStep alloc] initWithSettings:settings];
        if ([timeZone hasZones]) {
            [steps addObject:timeZone];
        }
        if (settings.accountHasNoPassword) {
            [steps addObject:[[SAPasswordStep alloc] initWithSettings:settings]];
        }
        if (settings.remoteLoginRunning) {
            [steps addObject:[[SARemoteLoginStep alloc] initWithSettings:settings]];
        }
        [steps addObject:[[SAThankYouStep alloc] initWithSettings:settings]];

        /* The window also gives the assistant its menu bar: Quit, Hide
         * and the editing commands the password fields need. */
        GSAssistantWindow *assistant = [[GSAssistantWindow alloc]
            initWithLayoutStyle:GSAssistantLayoutStyleInstaller
                          title:NSLocalizedString(@"Setup Assistant", @"")
                           icon:[NSImage imageNamed:@"NSApplicationIcon"]
                          steps:steps];
        assistant.delegate = delegate;
        delegate.assistant = assistant;
        [assistant showWindow:nil];
        [[assistant window] makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        [NSApp run];
    }
    return 0;
}

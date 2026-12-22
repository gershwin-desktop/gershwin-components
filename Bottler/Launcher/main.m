/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The program inside every application Bottler makes.  It starts the Windows
   program and stays until the last of its processes has ended, because the
   desktop ties windows to applications by the process that started them. */

#import <Foundation/Foundation.h>
#import "BTBundleKeys.h"
#import "BTLaunchArguments.h"
#import "BTPrefix.h"
#import "BTWineLinks.h"
#import "BTWineStore.h"

#include <errno.h>
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#ifdef __linux__
#include <sys/prctl.h>
#else
#include <sys/procctl.h>
#endif

static volatile sig_atomic_t endRequested = 0;

/* What the child ends with when Wine cannot be started. */
static const int noWineStatus = 127;

static void requestEnd(int number)
{
    (void)number;
    endRequested = 1;
}

/* Wine detaches the second processes of a program.  They come back to this
   one instead of leaving the application's windows without an owner. */
static BOOL keepDescendants(void)
{
#ifdef __linux__
    return prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0) == 0;
#else
    return procctl(P_PID, getpid(), PROC_REAP_ACQUIRE, NULL) == 0;
#endif
}

static int fail(NSString *text)
{
    fprintf(stderr, "%s: %s\n", [[[NSProcessInfo processInfo] processName] UTF8String], [text UTF8String]);
    return 1;
}

static char **cStrings(NSArray *strings)
{
    NSUInteger count = [strings count];
    char **result = calloc(count + 1, sizeof(char *));
    for (NSUInteger i = 0; i < count; i++) {
        result[i] = strdup([[strings objectAtIndex:i] UTF8String]);
    }
    return result;
}

static pid_t start(NSArray *command, char **environment, NSString *folder)
{
    char **arguments = cStrings(command);
    const char *directory = [folder fileSystemRepresentation];
    pid_t child = fork();
    if (child == 0) {
        if (directory == NULL || chdir(directory) == 0) {
            execve(arguments[0], arguments, environment);
        }
        fprintf(stderr, "%s: %s\n", arguments[0], strerror(errno));
        _exit(noWineStatus);
    }
    return child;
}

static int run(void)
{
    NSBundle *bundle = [NSBundle mainBundle];
    NSDictionary *info = [bundle infoDictionary];
    NSString *program = [info objectForKey:BTProgramKey];
    NSString *version = [info objectForKey:BTWineVersionKey];
    if (program == nil || version == nil) {
        return fail(NSLocalizedString(@"This application is damaged.", @"Error"));
    }
    BTWineStore *store = [[[BTWineStore alloc] initWithDirectory:[BTWineStore defaultDirectory]
                                                         version:version] autorelease];
    /* A program that replaces a system file could have changed the one all
       applications share. */
    if (![store isInstalled] || [[store changedFiles] count] > 0) {
        return fail(NSLocalizedString(@"The software needed for Windows programs is missing or damaged. "
                                      @"Open Bottler to install it again.", @"Error"));
    }
    BTPrefix *prefix = [[[BTPrefix alloc]
        initWithDirectory:[[bundle resourcePath] stringByAppendingPathComponent:BTWindowsFolderName]
            wineDirectory:[store wineDirectory]] autorelease];
    NSError *error = nil;
    if (![BTWineLinks pointPrefix:[prefix directory] atWine:[store wineDirectory] error:&error]) {
        return fail([error localizedDescription]);
    }
    if (![prefix isRunning]) {
        CGFloat scale = [[NSUserDefaults standardUserDefaults] floatForKey:@"GSScaleFactor"];
        if (![prefix setDotsPerInch:(unsigned int)lround(96 * (scale > 0 ? scale : 1)) error:&error]) {
            return fail([error localizedDescription]);
        }
    }

    NSArray *arguments = [[NSProcessInfo processInfo] arguments];
    NSMutableArray *command = [NSMutableArray arrayWithObjects:[prefix winePath], program, nil];
    [command addObjectsFromArray:[info objectForKey:BTArgumentsKey] ?: @[]];
    [command addObjectsFromArray:
        BTLaunchArguments([arguments subarrayWithRange:NSMakeRange(1, [arguments count] - 1)], prefix)];
    NSMutableArray *variables = [NSMutableArray array];
    NSDictionary *environment = [prefix environmentWithBase:[[NSProcessInfo processInfo] environment]];
    for (NSString *name in environment) {
        [variables addObject:[NSString stringWithFormat:@"%@=%@", name, [environment objectForKey:name]]];
    }
    char **cEnvironment = cStrings(variables);
    NSString *folder = [prefix pathForWindowsPath:[info objectForKey:BTWorkingFolderKey]];
    if (folder == nil) {
        folder = [[prefix pathForWindowsPath:program] stringByDeletingLastPathComponent];
    }
    if (folder == nil) {
        return fail([NSString stringWithFormat:
            NSLocalizedString(@"The program \"%@\" is missing.", @"Error with a Windows path"), program]);
    }

    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_handler = requestEnd;
    if (!keepDescendants() || sigaction(SIGTERM, &action, NULL) != 0 || sigaction(SIGINT, &action, NULL) != 0
        || sigaction(SIGHUP, &action, NULL) != 0) {
        return fail([NSString stringWithUTF8String:strerror(errno)]);
    }
    pid_t child = start(command, cEnvironment, folder);
    if (child < 0) {
        return fail([NSString stringWithUTF8String:strerror(errno)]);
    }
    int result = 0;
    BOOL ending = NO;
    for (;;) {
        int status = 0;
        pid_t ended = waitpid(-1, &status, 0);
        if (ended < 0 && errno == ECHILD) {
            return result;
        }
        /* Workspace reports every status but 0 as an error of the application.
           Windows programs end with any number after normal use, and Wine
           shows a crash itself, so only a Wine that did not start counts. */
        if (ended == child && WIFEXITED(status) && WEXITSTATUS(status) == noWineStatus) {
            result = 1;
        }
        if (endRequested && !ending) {
            ending = YES;
            start(@[[prefix wineServerPath], @"-k"], cEnvironment, nil);
        }
    }
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    int result = run();
    [pool release];
    return result;
}

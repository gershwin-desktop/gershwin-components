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
#import "BTDesktopRequests.h"
#import "BTLaunchArguments.h"
#import "BTLinuxLayer.h"
#import "BTMenuBridge.h"
#import "BTMenuKeys.h"
#import "BTPrefix.h"
#import "BTWineStore.h"

#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <signal.h>
#include <stdint.h>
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

/* What the child ends with when Wine cannot be started. */
static const int noWineStatus = 127;

/* A signal handler may do little more than write, and what it writes wakes
   the run loop, which also waits for the desktop's requests. */
static int signalPipe[2];

static void noteSignal(int number)
{
    int before = errno;
    char mark = number == SIGCHLD ? 'c' : 'e';
    ssize_t written = write(signalPipe[1], &mark, 1);
    (void)written;
    errno = before;
}

static BOOL watchSignals(void)
{
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_handler = noteSignal;
    action.sa_flags = SA_RESTART;
    if (pipe(signalPipe) != 0) {
        return NO;
    }
    for (int i = 0; i < 2; i++) {
        /* A full pipe already holds enough to wake the run loop. */
        if (fcntl(signalPipe[i], F_SETFL, O_NONBLOCK) != 0) {
            return NO;
        }
    }
    return sigaction(SIGCHLD, &action, NULL) == 0 && sigaction(SIGTERM, &action, NULL) == 0
        && sigaction(SIGINT, &action, NULL) == 0 && sigaction(SIGHUP, &action, NULL) == 0;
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
        /* Wine's processes must not hold on to the application's name. */
        closefrom(3);
        if (directory == NULL || chdir(directory) == 0) {
            execve(arguments[0], arguments, environment);
        }
        fprintf(stderr, "%s: %s\n", arguments[0], strerror(errno));
        _exit(noWineStatus);
    }
    for (char **argument = arguments; *argument != NULL; argument++) {
        free(*argument);
    }
    free(arguments);
    return child;
}

/* The program while it runs, with all processes that came from it. */
@interface BTRunningProgram : NSObject <BTDesktopRequestHandler, RunLoopEvents>
{
    BTPrefix *_prefix;
    NSArray *_command;
    NSString *_folder;
    NSDictionary *_openArguments;
    NSString *_windowProgram;
    char **_environment;
    BTDesktopRequests *_requests;
    pid_t _first;
    int _result;
    BOOL _ending;
    BOOL _ended;
}

/* windowProgram is the file name of the program that has the windows. */
- (id)initWithPrefix:(BTPrefix *)prefix command:(NSArray *)command folder:(NSString *)folder
         environment:(NSDictionary *)own openArguments:(NSDictionary *)openArguments
       windowProgram:(NSString *)windowProgram;
/* Returns the launcher's exit status once the last process has ended. */
- (int)runWithArguments:(NSArray *)arguments requests:(BTDesktopRequests *)requests;

@end

@implementation BTRunningProgram

- (id)initWithPrefix:(BTPrefix *)prefix command:(NSArray *)command folder:(NSString *)folder
         environment:(NSDictionary *)own openArguments:(NSDictionary *)openArguments
       windowProgram:(NSString *)windowProgram
{
    self = [super init];
    if (self != nil) {
        _prefix = [prefix retain];
        _command = [command copy];
        _folder = [folder copy];
        _openArguments = [openArguments copy];
        _windowProgram = [windowProgram copy];
        NSMutableArray *variables = [NSMutableArray array];
        NSMutableDictionary *base = [NSMutableDictionary dictionaryWithDictionary:own];
        [base addEntriesFromDictionary:[[NSProcessInfo processInfo] environment]];
        NSDictionary *environment = [prefix environmentWithBase:base];
        for (NSString *name in environment) {
            [variables addObject:[NSString stringWithFormat:@"%@=%@", name, [environment objectForKey:name]]];
        }
        _environment = cStrings(variables);
    }
    return self;
}

- (void)dealloc
{
    for (char **variable = _environment; *variable != NULL; variable++) {
        free(*variable);
    }
    free(_environment);
    [_prefix release];
    [_command release];
    [_folder release];
    [_openArguments release];
    [_windowProgram release];
    [super dealloc];
}

- (pid_t)startWithArguments:(NSArray *)arguments
{
    return start([_command arrayByAddingObjectsFromArray:BTLaunchArguments(arguments, _openArguments, _prefix)],
                 _environment, _folder);
}

/* A program that has one window for everything passes the document on to the
   one that runs already, as in Windows; any other opens a second window. */
- (BOOL)openArguments:(NSArray *)arguments
{
    return !_ending && [self startWithArguments:arguments] > 0;
}

- (void)bringForward
{
    [_requests raiseWindows];
}

/* Without force, this closes the windows, and the program may ask what to do
   with unsaved documents. */
- (void)askToQuit
{
    start(@[[_prefix winePath], @"taskkill.exe", @"/im", _windowProgram], _environment, nil);
}

- (void)collectEndedProcesses
{
    for (;;) {
        int status = 0;
        pid_t ended = waitpid(-1, &status, WNOHANG);
        if (ended < 0 && errno == EINTR) {
            continue;
        }
        if (ended <= 0) {
            _ended = ended < 0;
            return;
        }
        /* Filer reports every status but 0 as an error of the application.
           Windows programs end with any number after normal use, and Wine
           shows a crash itself, so only a Wine that did not start counts. */
        if (ended == _first && WIFEXITED(status) && WEXITSTATUS(status) == noWineStatus) {
            _result = 1;
        }
    }
}

- (void)receivedEvent:(void *)data type:(RunLoopEventType)type extra:(void *)extra forMode:(NSString *)mode
{
    (void)data;
    (void)type;
    (void)extra;
    (void)mode;
    char marks[64];
    ssize_t count;
    BOOL end = NO;
    while ((count = read(signalPipe[0], marks, sizeof(marks))) > 0) {
        end = end || memchr(marks, 'e', (size_t)count) != NULL;
    }
    if (end && !_ending) {
        _ending = YES;
        start(@[[_prefix wineServerPath], @"-k"], _environment, nil);
    }
    [self collectEndedProcesses];
}

- (int)runWithArguments:(NSArray *)arguments requests:(BTDesktopRequests *)requests
{
    _requests = requests;
    _first = [self startWithArguments:arguments];
    if (_first < 0) {
        return fail([NSString stringWithUTF8String:strerror(errno)]);
    }
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    [loop addEvent:(void *)(intptr_t)signalPipe[0] type:ET_RDESC watcher:self forMode:NSDefaultRunLoopMode];
    while (!_ended) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        [loop runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]];
        [pool release];
    }
    [loop removeEvent:(void *)(intptr_t)signalPipe[0] type:ET_RDESC forMode:NSDefaultRunLoopMode all:YES];
    return _result;
}

@end

/* The program that made this application and can get what it shares. */
static NSString *bottlerPath(void)
{
    for (NSString *folder in NSSearchPathForDirectoriesInDomains(NSApplicationDirectory, NSAllDomainsMask, YES)) {
        NSString *path = [folder stringByAppendingPathComponent:@"Bottler.app/Bottler"];
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
            return path;
        }
    }
    return nil;
}

static int run(BTDesktopRequests *requests)
{
    NSBundle *bundle = [NSBundle mainBundle];
    NSDictionary *info = [bundle infoDictionary];
    NSString *program = [info objectForKey:BTProgramKey];
    BTWineStore *store = [BTWineStore storeForApplicationInfo:info];
    if (program == nil || store == nil) {
        return fail(NSLocalizedString(@"This application is damaged.", @"Error"));
    }
    /* A program that replaces a system file could have changed the one all
       applications share.  Bottler also says in a window why the computer
       cannot run Windows programs. */
    if (![store isReady] || BTLinuxLayerProblem() != nil) {
        NSString *bottler = bottlerPath();
        if (bottler == nil) {
            return fail(BTLinuxLayerProblem() ?: NSLocalizedString(@"The software needed for Windows programs is missing or damaged. "
                                          @"Install Bottler, then open this application again.", @"Error"));
        }
        [[NSTask launchedTaskWithLaunchPath:bottler
                                  arguments:@[@"-restoreLayers", [bundle bundlePath]]] waitUntilExit];
        store = [BTWineStore storeForApplicationInfo:info];
        /* Bottler has said why. */
        if (![store isReady] || BTLinuxLayerProblem() != nil) {
            return 1;
        }
    }
    NSError *error = nil;
    BTPrefix *prefix = [store prefixInResources:[bundle resourcePath] info:info error:&error];
    [prefix setHiddenLibraries:[info objectForKey:BTHiddenLibrariesKey]];
    if (prefix == nil || ![prefix prepareForStartWithError:&error]) {
        return fail([error localizedDescription]);
    }

    NSMutableArray *command = [NSMutableArray arrayWithObject:[prefix winePath]];
    NSString *windowProgram = [[program componentsSeparatedByString:@"\\"] lastObject];
    if ([[info objectForKey:BTConsoleKey] boolValue]) {
        [command addObject:BTConsoleProgram];
        windowProgram = BTConsoleWindowProgram;
    }
    [command addObject:program];
    BOOL showsMenus = [([info objectForKey:BTGlobalMenuKey] ?: @YES) boolValue];
    if (showsMenus) {
        [command addObjectsFromArray:BTNativeMenuArguments([prefix pathForWindowsPath:program])];
    }
    [command addObjectsFromArray:[info objectForKey:BTArgumentsKey] ?: @[]];
    NSString *folder = [prefix pathForWindowsPath:[info objectForKey:BTWorkingFolderKey]];
    if (folder == nil) {
        folder = [[prefix pathForWindowsPath:program] stringByDeletingLastPathComponent];
    }
    if (folder == nil) {
        return fail([NSString stringWithFormat:
            NSLocalizedString(@"The program \"%@\" is missing.", @"Error with a Windows path"), program]);
    }

    if (!keepDescendants() || !watchSignals()) {
        return fail([NSString stringWithUTF8String:strerror(errno)]);
    }
    BTRunningProgram *running = [[[BTRunningProgram alloc] initWithPrefix:prefix command:command folder:folder
                                                              environment:[info objectForKey:BTEnvironmentKey] ?: @{}
                                                            openArguments:[info objectForKey:BTOpenArgumentsKey]
                                                            windowProgram:windowProgram] autorelease];
    [requests setHandler:running];
    BTMenuBridge *menus = nil;
    if (showsMenus) {
        menus = [[[BTMenuBridge alloc] initWithPrefix:prefix programs:
            [[bundle resourcePath] stringByAppendingPathComponent:BTWindowsMenusFolderName]] autorelease];
        /* The program can be used all the same. */
        if (![menus startWithError:&error]) {
            fail([error localizedDescription]);
        }
    }
    NSArray *arguments = [[NSProcessInfo processInfo] arguments];
    int result = [running runWithArguments:[arguments subarrayWithRange:NSMakeRange(1, [arguments count] - 1)]
                                  requests:requests];
    [menus stop];
    if (![prefix finishAfterEndWithError:&error]) {
        return fail([error localizedDescription]);
    }
    return result;
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    BTDesktopRequests *requests = [[BTDesktopRequests alloc]
        initWithApplicationPath:[[NSBundle mainBundle] bundlePath]];
    /* First of all, because Filer asks for the second of several
       documents a moment after it has started the application with the first.
       What it asks waits for the run loop.  A second copy of the same
       application runs without the name, and the desktop goes on talking to
       the first. */
    [requests start];
    int result = run(requests);
    [requests stop];
    [requests release];
    [pool release];
    return result;
}

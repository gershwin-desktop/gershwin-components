/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Crash reports (Q434): copies of this tool install the handler and
   crash in each way MenuNext can (a signal from outside, a bad pointer,
   a stack overflow, an uncaught exception); the report lands in the log
   and the copy ends by the signal, as a supervisor must see it.  A link
   planted where the log goes is not written through.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBCrashHandler.h"
#include <limits.h>
#include <signal.h>
#include <sys/stat.h>
#include <sys/resource.h>
#include <pthread.h>
#include <sys/wait.h>
#include <unistd.h>
#ifdef __linux__
#include <sys/prctl.h>
#endif

static volatile int gSink;
/* Never reached: the stack ends first. */
static volatile int gDeepest = INT_MAX;

static int Recurse(int depth)
{
    volatile char frame[512];
    frame[0] = (char)depth;
    if (depth >= gDeepest) {
        return 0;
    }
    return Recurse(depth + 1) + frame[0];
}

/* A thread Menu starts: its own signal stack first, then too deep. */
static void *OverflowThread(void *unused)
{
    (void)unused;
    MBCrashHandlerPrepareThread();
    gSink = Recurse(0);
    return NULL;
}

/* The crashes, in a copy of this tool. */
static int Child(const char *mode)
{
    /* No core files from the test: a zero hard limit cannot be raised
       by the handler. */
    struct rlimit none = { 0, 0 };
    setrlimit(RLIMIT_CORE, &none);
    MBCrashHandlerInstall();
#ifdef __linux__
    prctl(PR_SET_DUMPABLE, 0, 0, 0, 0);
#endif
    if (strcmp(mode, "kill") == 0) {
        kill(getpid(), SIGSEGV);
    } else if (strcmp(mode, "pointer") == 0) {
        int *volatile nowhere = NULL;
        gSink = *nowhere;
    } else if (strcmp(mode, "overflow") == 0) {
        gSink = Recurse(0);
    } else if (strcmp(mode, "thread-overflow") == 0) {
        pthread_t thread;
        pthread_create(&thread, NULL, OverflowThread, NULL);
        pthread_join(thread, NULL);
    } else if (strcmp(mode, "exception") == 0) {
        [NSException raise:NSInternalInconsistencyException format:@"a test of the crash log"];
    } else if (strcmp(mode, "quiet") == 0) {
        return 0;
    }
    sleep(5);
    return 3;
}

/* Runs a copy with the log at path; its wait status. */
static int Run(const char *self, const char *mode, NSString *path)
{
    pid_t pid = fork();
    if (pid == 0) {
        setenv("MENU_CRASH_LOG", [path fileSystemRepresentation], 1);
        /* Where the report goes when the log cannot be written. */
        freopen("/dev/null", "w", stderr);
        execl(self, self, mode, (char *)NULL);
        _exit(127);
    }
    int status = 0;
    waitpid(pid, &status, 0);
    return status;
}

static NSString *Read(NSString *path)
{
    return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] ?: @"";
}

static BOOL Has(NSString *text, NSString *part)
{
    return [text rangeOfString:part].location != NSNotFound;
}

int main(int argc, char **argv)
{
    if (argc > 1) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        int result = Child(argv[1]);
        [pool release];
        return result;
    }
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    char self[PATH_MAX];
    if (realpath(argv[0], self) == NULL) {
        strcpy(self, argv[0]);
    }
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                     [NSString stringWithFormat:@"t_CrashHandler-%d", (int)getpid()]];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES
                                               attributes:nil error:NULL];

    NSString *log;
    NSString *text;
    int status;

    START_SET("numbers without the C library")
    char buffer[32];
    PASS(MBCrashFormatNumber(buffer, 0) == 1 && strcmp(buffer, "0") == 0, "zero");
    PASS(MBCrashFormatNumber(buffer, 11) == 2 && strcmp(buffer, "11") == 0, "eleven");
    PASS(MBCrashFormatNumber(buffer, 4294967295UL) == 10 && strcmp(buffer, "4294967295") == 0,
         "the largest 32-bit value");
    END_SET("numbers without the C library")

    START_SET("a fatal signal writes the log")
    log = [dir stringByAppendingPathComponent:@"kill.log"];
    status = Run(self, "kill", log);
    text = Read(log);
    PASS(WIFSIGNALED(status) && WTERMSIG(status) == SIGSEGV,
         "SEGV from outside: the process ends by the signal");
    PASS(Has(text, @"Installing crash handlers (log="), "the start is logged");
    PASS(Has(text, @"=== MenuNext fatal signal ===\nsignal=11 code="), "the signal is named");
    PASS(Has(text, @"=== End fatal signal report ==="), "the report is complete");
    PASS(Has(text, @"t_CrashHandler"), "with a backtrace");

    log = [dir stringByAppendingPathComponent:@"pointer.log"];
    status = Run(self, "pointer", log);
    text = Read(log);
    PASS(WIFSIGNALED(status) && WTERMSIG(status) == SIGSEGV && Has(text, @"signal=11"),
         "a bad pointer is reported and ends by SEGV");

    log = [dir stringByAppendingPathComponent:@"overflow.log"];
    status = Run(self, "overflow", log);
    text = Read(log);
    PASS(WIFSIGNALED(status) && WTERMSIG(status) == SIGSEGV
         && Has(text, @"=== End fatal signal report ==="),
         "a stack overflow is reported, on the alternate stack");

    log = [dir stringByAppendingPathComponent:@"thread-overflow.log"];
    status = Run(self, "thread-overflow", log);
    text = Read(log);
    PASS(WIFSIGNALED(status) && WTERMSIG(status) == SIGSEGV
         && Has(text, @"=== End fatal signal report ==="),
         "a stack overflow on another thread is reported too (S38)");

    log = [dir stringByAppendingPathComponent:@"exception.log"];
    status = Run(self, "exception", log);
    text = Read(log);
    PASS(Has(text, @"=== MenuNext uncaught exception ===")
         && Has(text, @"reason=a test of the crash log"),
         "an uncaught exception is logged with its reason");
    PASS(WIFSIGNALED(status) && WTERMSIG(status) == SIGABRT && Has(text, @"signal=6"),
         "and aborts with a report of its own");
    END_SET("a fatal signal writes the log")

    START_SET("the log file")
    NSString *target = [dir stringByAppendingPathComponent:@"target"];
    [@"keep\n" writeToFile:target atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    log = [dir stringByAppendingPathComponent:@"planted.log"];
    symlink([target fileSystemRepresentation], [log fileSystemRepresentation]);
    status = Run(self, "kill", log);
    PASS([Read(target) isEqualToString:@"keep\n"], "a link where the log goes is not followed");
    PASS(WIFSIGNALED(status) && WTERMSIG(status) == SIGSEGV, "the crash still ends the process");

    log = [dir stringByAppendingPathComponent:@"quiet.log"];
    status = Run(self, "quiet", log);
    PASS(WIFEXITED(status) && WEXITSTATUS(status) == 0 && !Has(Read(log), @"fatal"),
         "a process that does not crash logs only its start");
    struct stat info;
    PASS(stat([log fileSystemRepresentation], &info) == 0 && info.st_uid == geteuid(),
         "the log is the user's");
    END_SET("the log file")

    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    [pool release];
    return 0;
}

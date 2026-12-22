/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Crash reports: copies of this tool install Menu's crash handlers and
   crash in each way Menu can (a signal from outside, a bad pointer, a
   stack overflow, an uncaught exception).  The report lands in the log and
   the copy ends by the signal, so a core can be written and whoever waits
   for Menu sees a crash, not an exit status.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "CrashHandler.h"
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/stat.h>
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

/* Whether the log's descriptor is closed when Menu starts a program:
   0 when it is, 4 when it is left open, 5 when no descriptor is the log. */
static int LogDescriptorState(void)
{
    struct stat logInfo;
    if (stat(getenv("MENU_CRASH_LOG"), &logInfo) != 0) {
        return 5;
    }
    for (int fd = 3; fd < 1024; fd++) {
        struct stat info;
        if (fstat(fd, &info) == 0 && info.st_dev == logInfo.st_dev
            && info.st_ino == logInfo.st_ino) {
            return (fcntl(fd, F_GETFD) & FD_CLOEXEC) ? 0 : 4;
        }
    }
    return 5;
}

/* The crashes, in a copy of this tool. */
static int Child(const char *mode)
{
    /* No core files from the test: a zero hard limit cannot be raised by
       the handler. */
    struct rlimit none = { 0, 0 };
    setrlimit(RLIMIT_CORE, &none);
    MenuInstallCrashHandlers();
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
        /* Any NSThread, started as Menu starts its threads. */
        [NSThread detachNewThreadWithBlock:^{
            gSink = Recurse(0);
        }];
    } else if (strcmp(mode, "abort") == 0) {
        abort();
    } else if (strcmp(mode, "exception") == 0) {
        [NSException raise:NSInternalInconsistencyException format:@"a test of the crash log"];
    } else if (strcmp(mode, "quiet") == 0) {
        return 0;
    } else if (strcmp(mode, "descriptor") == 0) {
        return LogDescriptorState();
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
        if (freopen("/dev/null", "w", stderr) == NULL) {
            _exit(126);
        }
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

static BOOL EndedBy(int status, int sig)
{
    return WIFSIGNALED(status) && WTERMSIG(status) == sig;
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
        strncpy(self, argv[0], sizeof(self) - 1);
        self[sizeof(self) - 1] = '\0';
    }
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                     [NSString stringWithFormat:@"t_CrashHandler-%d", (int)getpid()]];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES
                                               attributes:nil error:NULL];
    NSString *log;
    NSString *text;
    int status;

    START_SET("a crash ends by its signal")
    log = [dir stringByAppendingPathComponent:@"kill.log"];
    status = Run(self, "kill", log);
    text = Read(log);
    PASS(EndedBy(status, SIGSEGV), "SEGV from outside: the process ends by the signal");
    PASS(Has(text, @"Installing crash handlers (log="), "the start is logged");
    PASS(Has(text, @"=== Menu.app fatal signal ===\nsignal=11 code="), "the signal is named");
    PASS(Has(text, @"=== End fatal signal report ==="), "the report is complete");

    log = [dir stringByAppendingPathComponent:@"pointer.log"];
    status = Run(self, "pointer", log);
    PASS(EndedBy(status, SIGSEGV) && Has(Read(log), @"signal=11"),
         "a bad pointer is reported and ends by SEGV");

    log = [dir stringByAppendingPathComponent:@"overflow.log"];
    status = Run(self, "overflow", log);
    PASS(EndedBy(status, SIGSEGV) && Has(Read(log), @"=== End fatal signal report ==="),
         "a stack overflow is reported, on the alternate stack, and ends by SEGV");

    log = [dir stringByAppendingPathComponent:@"thread-overflow.log"];
    status = Run(self, "thread-overflow", log);
    PASS(EndedBy(status, SIGSEGV) && Has(Read(log), @"=== End fatal signal report ==="),
         "a stack overflow on another thread is reported too (S38)");

    log = [dir stringByAppendingPathComponent:@"abort.log"];
    status = Run(self, "abort", log);
    PASS(EndedBy(status, SIGABRT) && Has(Read(log), @"signal=6"),
         "abort() is reported and ends by ABRT");

    log = [dir stringByAppendingPathComponent:@"exception.log"];
    status = Run(self, "exception", log);
    text = Read(log);
    PASS(Has(text, @"=== Menu.app uncaught exception ===")
         && Has(text, @"reason=a test of the crash log"),
         "an uncaught exception is logged with its reason");
    PASS(EndedBy(status, SIGABRT) && Has(text, @"signal=6"),
         "and aborts with a report of its own");

    log = [dir stringByAppendingPathComponent:@"quiet.log"];
    status = Run(self, "quiet", log);
    PASS(WIFEXITED(status) && WEXITSTATUS(status) == 0 && !Has(Read(log), @"fatal"),
         "a process that does not crash logs only its start");
    END_SET("a crash ends by its signal")

    START_SET("the log file")
    NSString *target = [dir stringByAppendingPathComponent:@"target"];
    [@"keep\n" writeToFile:target atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    log = [dir stringByAppendingPathComponent:@"planted.log"];
    symlink([target fileSystemRepresentation], [log fileSystemRepresentation]);
    status = Run(self, "kill", log);
    PASS_EQUAL(Read(target), @"keep\n", "a link planted where the log goes is not followed");
    PASS(EndedBy(status, SIGSEGV), "the crash still ends the process");

    log = [dir stringByAppendingPathComponent:@"descriptor.log"];
    status = Run(self, "descriptor", log);
    PASS(WIFEXITED(status) && WEXITSTATUS(status) == 0,
         "the log is closed in the programs Menu starts");

    struct stat info;
    log = [dir stringByAppendingPathComponent:@"quiet.log"];
    PASS(stat([log fileSystemRepresentation], &info) == 0 && info.st_uid == geteuid(),
         "the log is the user's");

    /* Only root can give a file to another user. */
    if (geteuid() == 0) {
        log = [dir stringByAppendingPathComponent:@"others.log"];
        [@"theirs\n" writeToFile:log atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        PASS(chown([log fileSystemRepresentation], 65534, 65534) == 0, "a log of another user");
        status = Run(self, "kill", log);
        PASS_EQUAL(Read(log), @"theirs\n", "is not written to");
        PASS(EndedBy(status, SIGSEGV), "and the crash still ends the process");
    }
    END_SET("the log file")

    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    [pool release];
    return 0;
}

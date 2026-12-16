/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* How MenuNext lives and ends: a hangup and a closed stdout do not end
   it (Q429); a quit request is handled while a menu is open, a second
   one ends it at once, and a quit that hangs ends after 3 s (Q430);
   timers run while a menu is tracked or a panel is modal (Q435); the
   memory a burst freed is given back.  The ways out run in copies of
   this tool.  Headless. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBLifecycle.h"
#include <errno.h>
#include <limits.h>
#include <signal.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

/* Resident kilobytes of this process (Linux). */
static long ResidentKB(void)
{
    long pages = 0;
    long resident = 0;
    FILE *f = fopen("/proc/self/statm", "r");
    if (f == NULL) {
        return -1;
    }
    if (fscanf(f, "%ld %ld", &pages, &resident) != 2) {
        resident = -1;
    }
    fclose(f);
    return resident < 0 ? -1 : resident * (sysconf(_SC_PAGESIZE) / 1024);
}

static double Now(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return now.tv_sec + now.tv_nsec / 1e9;
}

/* The ways out, in a copy of this tool. */
static int Child(const char *mode)
{
    if (strcmp(mode, "early") == 0) {
        /* TERM while starting, before the pipe: held, then handled. */
        MBLifecycleIgnoreSignals();
        raise(SIGTERM);
        usleep(200000);
        MBLifecycleCatchTermination(MBRunLoopModes(), ^(int signal) {
            exit(signal == SIGTERM ? 7 : 8);
        });
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:2]];
        return 3;
    }
    MBLifecycleCatchTermination(MBRunLoopModes(), ^(int signal) {
        (void)signal;
    });
    if (strcmp(mode, "twice") == 0) {
        raise(SIGTERM);
        raise(SIGTERM);
    } else if (strcmp(mode, "hang") == 0) {
        raise(SIGTERM);
    } else if (strcmp(mode, "bound") == 0) {
        MBLifecycleBoundQuit();
    }
    /* A quit that never finishes. */
    for (int i = 0; i < 100; i++) {
        usleep(100000);
    }
    return 3;
}

/* Runs a copy; its wait status and how long it ran. */
static int Run(const char *self, const char *mode, double *seconds)
{
    double start = Now();
    pid_t pid = fork();
    if (pid == 0) {
        execl(self, self, mode, (char *)NULL);
        _exit(127);
    }
    int status = 0;
    waitpid(pid, &status, 0);
    *seconds = Now() - start;
    return status;
}

/* The run loop in one mode for a while, as a menu's tracking loop runs
   it. */
static void RunIn(NSString *mode, NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:mode beforeDate:end];
    }
}

@interface Tick : NSObject
@property (nonatomic) int count;
@end

@implementation Tick
- (void)fire:(NSTimer *)timer
{
    (void)timer;
    self.count++;
}
@end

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

    START_SET("ignored signals")
    MBLifecycleIgnoreSignals();
    raise(SIGHUP);
    PASS(YES, "a hangup does not end the process");
    int fds[2];
    if (pipe(fds) != 0) {
        fds[0] = fds[1] = -1;
    }
    close(fds[0]);
    errno = 0;
    ssize_t written = write(fds[1], "x", 1);
    PASS(written == -1 && errno == EPIPE, "writing to a closed output fails instead of ending it");
    close(fds[1]);
    END_SET("ignored signals")

    START_SET("timer fires while tracking")
    NSArray *modes = MBRunLoopModes();
    PASS([modes containsObject:NSDefaultRunLoopMode]
         && [modes containsObject:NSEventTrackingRunLoopMode]
         && [modes containsObject:NSModalPanelRunLoopMode], "the three modes are named");
    Tick *tick = [[Tick new] autorelease];
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.01 target:tick selector:@selector(fire:)
                                           userInfo:nil repeats:YES];
    for (NSString *mode in modes) {
        [[NSRunLoop currentRunLoop] addTimer:timer forMode:mode];
    }
    RunIn(NSEventTrackingRunLoopMode, 0.1);
    PASS(tick.count > 0, "a timer fires while a menu is tracked");
    int before = tick.count;
    RunIn(NSModalPanelRunLoopMode, 0.1);
    PASS(tick.count > before, "and while a panel is modal");
    [timer invalidate];
    END_SET("timer fires while tracking")

    START_SET("quit requests")
    __block int quitWith = 0;
    __block int quits = 0;
    PASS(MBLifecycleCatchTermination(MBRunLoopModes(), ^(int signal) {
        quitWith = signal;
        quits++;
    }), "the signals are caught");
    raise(SIGTERM);
    alarm(0);
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:1.0];
    while (quits == 0 && [limit timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSEventTrackingRunLoopMode beforeDate:limit];
    }
    PASS(quitWith == SIGTERM, "TERM reaches the run loop while a menu is tracked");

    double seconds = 0;
    int status = Run(self, "twice", &seconds);
    PASS(WIFEXITED(status) && WEXITSTATUS(status) == 128 + SIGTERM && seconds < 2,
         "a second TERM ends the process at once");
    status = Run(self, "early", &seconds);
    PASS(WIFEXITED(status) && WEXITSTATUS(status) == 7,
         "a TERM that comes while starting waits for the pipe and quits then");
    status = Run(self, "hang", &seconds);
    PASS(WIFEXITED(status) && WEXITSTATUS(status) == 1 && seconds > 2.5 && seconds < 5,
         "a quit that hangs ends after 3 s (%.1f s)", seconds);
    status = Run(self, "bound", &seconds);
    PASS(WIFEXITED(status) && WEXITSTATUS(status) == 1 && seconds > 2.5 && seconds < 5,
         "so does one another Menu asked for (%.1f s)", seconds);
    END_SET("quit requests")

    START_SET("freed memory given back")
#ifndef __GLIBC__
    SKIP("the allocators of the BSDs give freed pages back on their own")
#endif
    /* A burst of small blocks with one survivor on top: glibc keeps the
       freed pages below it resident until they are trimmed. */
    enum { count = 8192, size = 1024 };
    char **blocks = malloc(count * sizeof(char *));
    for (int i = 0; i < count; i++) {
        blocks[i] = malloc(size);
        memset(blocks[i], i & 0xff, size);
    }
    for (int i = 0; i < count - 1; i++) {
        free(blocks[i]);
    }
    long before = ResidentKB();
    MBLifecycleReleaseFreedMemory();
    long after = ResidentKB();
    PASS(before > 0 && before - after >= 4096,
         "the pages of a freed burst leave the resident set (%ld -> %ld KB)", before, after);
    free(blocks[count - 1]);
    free(blocks);
    END_SET("freed memory given back")

    [pool release];
    return 0;
}

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBLifecycle.h"
#import "MBTakeover.h"
#import "MBXThread.h"
#import <AppKit/AppKit.h>
#include <fcntl.h>
#ifdef __GLIBC__
#include <malloc.h>
#endif
#include <pthread.h>
#include <signal.h>
#include <time.h>
#include <unistd.h>

/* The time an orderly quit has before it is cut short (Q430). */
static const unsigned MBQuitBound = 3;

static int gTerminationPipe[2] = { -1, -1 };
static volatile sig_atomic_t gTerminationSeen;

NSArray *MBRunLoopModes(void)
{
    /* GNUstep runs no loop in NSRunLoopCommonModes, so the modes are
       named one by one (Q435). */
    return @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode ];
}

/* how: SIG_BLOCK holds TERM and INT, SIG_UNBLOCK lets them come. */
static void MBHoldTermination(int how)
{
    sigset_t set;
    sigemptyset(&set);
    sigaddset(&set, SIGTERM);
    sigaddset(&set, SIGINT);
    pthread_sigmask(how, &set, NULL);
}

void MBLifecycleIgnoreSignals(void)
{
    signal(SIGPIPE, SIG_IGN);
    signal(SIGHUP, SIG_IGN);
    MBHoldTermination(SIG_BLOCK);
}

static void MBQuitTookTooLong(int sig)
{
    (void)sig;
    static const char message[] = "MenuNext: the quit took longer than 3 s; ending now\n";
    (void)write(STDERR_FILENO, message, sizeof(message) - 1);
    _exit(1);
}

/* Async-signal-safe: a byte down the pipe for the first signal, the end
   at once for a second. */
static void MBTerminationSignal(int sig)
{
    if (gTerminationSeen) {
        _exit(128 + sig);
    }
    gTerminationSeen = 1;
    alarm(MBQuitBound);
    unsigned char byte = (unsigned char)sig;
    (void)write(gTerminationPipe[1], &byte, 1);
}

void MBLifecycleBoundQuit(void)
{
    signal(SIGALRM, MBQuitTookTooLong);
    alarm(MBQuitBound);
}

/* Reads the pipe on the main run loop and hands the signal on. */
@interface MBTerminationReader : NSObject <RunLoopEvents>
@property (nonatomic, copy) void (^quit)(int signal);
@end

@implementation MBTerminationReader

- (void)receivedEvent:(void *)data type:(RunLoopEventType)type extra:(void *)extra
              forMode:(NSString *)mode
{
    (void)data;
    (void)type;
    (void)extra;
    (void)mode;
    unsigned char byte = 0;
    if (read(gTerminationPipe[0], &byte, 1) == 1 && self.quit != nil) {
        void (^quit)(int) = self.quit;
        /* Once: a quit already under way is not started again. */
        self.quit = nil;
        quit(byte);
    }
}

@end

BOOL MBLifecycleCatchTermination(NSArray *modes, void (^quit)(int signal))
{
    static MBTerminationReader *reader;
    if (pipe(gTerminationPipe) != 0) {
        return NO;
    }
    for (int i = 0; i < 2; i++) {
        fcntl(gTerminationPipe[i], F_SETFD, FD_CLOEXEC);
    }
    fcntl(gTerminationPipe[1], F_SETFL, O_NONBLOCK);
    reader = [[MBTerminationReader alloc] init];
    reader.quit = quit;
    for (NSString *mode in modes) {
        [[NSRunLoop currentRunLoop] addEvent:(void *)(uintptr_t)gTerminationPipe[0]
                                        type:ET_RDESC watcher:reader forMode:mode];
    }
    signal(SIGALRM, MBQuitTookTooLong);
    struct sigaction action = { 0 };
    action.sa_handler = MBTerminationSignal;
    sigemptyset(&action.sa_mask);
    action.sa_flags = SA_RESTART;
    sigaction(SIGTERM, &action, NULL);
    sigaction(SIGINT, &action, NULL);
    /* A request that came while MenuNext started is handled now. */
    MBHoldTermination(SIG_UNBLOCK);
    return YES;
}

void MBLifecycleWatch(MBXThread *xThread)
{
    MBLifecycleCatchTermination(MBRunLoopModes(), ^(int signal) {
        NSLog(@"MenuNext: quitting on signal %d", signal);
        [NSApp terminate:nil];
    });
    __weak MBXThread *weakThread = xThread;
    void (^taken)(void) = ^{
        [weakThread postToMain:^{
            NSLog(@"MenuNext: another Menu took over this display; quitting");
            MBLifecycleBoundQuit();
            [NSApp terminate:nil];
        }];
    };
    xThread.otherEvents = ^(XEvent *event) {
        if (MBTakeoverLost(event)) {
            taken();
        }
    };
    /* Runs first when the thread starts. */
    [xThread perform:^(Display *display) {
        if (!MBTakeoverMoveTo(display)) {
            taken();
        }
    }];
}

void MBLifecycleReleaseFreedMemory(void)
{
#ifdef __GLIBC__
    /* Every arena, the main heap's and those of the threads (the names read
       at start has one of its own). */
    malloc_trim(0);
#endif
}

static NSTimeInterval MBMonotonicNow(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return now.tv_sec + now.tv_nsec / 1e9;
}

@implementation MBQuietMemoryRelease {
    NSTimeInterval _quiet;
    NSArray *_modes;
    void (^_release)(void);
    NSTimeInterval _lastActivity;
}

- (instancetype)initWithQuiet:(NSTimeInterval)quiet modes:(NSArray *)modes
                      release:(void (^)(void))release
{
    self = [super init];
    if (self != nil) {
        _quiet = quiet;
        _modes = [modes copy];
        _release = [release copy];
    }
    return self;
}

- (void)noteActivity
{
    _lastActivity = MBMonotonicNow();
    if (!_pending) {
        _pending = YES;
        [self performSelector:@selector(quietCheck) withObject:nil afterDelay:_quiet
                      inModes:_modes];
    }
}

/* Rescheduled for the rest of the interval rather than cancelled and
   made again at each event, which would cost a timer per window switch. */
- (void)quietCheck
{
    NSTimeInterval left = _quiet - (MBMonotonicNow() - _lastActivity);
    /* A timer may fire a little early; that much is quiet enough. */
    if (left > 0.01) {
        [self performSelector:@selector(quietCheck) withObject:nil afterDelay:left
                      inModes:_modes];
        return;
    }
    _pending = NO;
    if (_release != nil) {
        _release();
    }
}

@end

void MBLifecycleLimitArenas(void)
{
#ifdef __GLIBC__
    mallopt(M_ARENA_MAX, 2);
#endif
}

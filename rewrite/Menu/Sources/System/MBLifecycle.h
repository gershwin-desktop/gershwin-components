/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class MBXThread;

/* How MenuNext lives and ends (S10): the run loop modes its timers and
 * pipes follow, the signals it ignores, and the way a quit request or
 * another Menu taking over the display ends it in order. */

/* The main run loop modes everything of MenuNext is scheduled in: a menu
   being tracked or a modal panel does not stop a timer or a pipe
   (Q435). */
NSArray *MBRunLoopModes(void);

/* A closed stdout and a terminal hangup do not end MenuNext (Q429).
   TERM and INT wait until MBLifecycleCatchTermination: the toolkit's
   backend puts in a handler of its own when it starts, which quits the
   application inside the signal handler and can corrupt the heap. */
void MBLifecycleIgnoreSignals(void);

/* SIGTERM and SIGINT reach the main run loop through a pipe read in
   modes, so a quit is handled while a menu is open (Q430); quit runs
   there with the signal.  From the first signal on, MenuNext has 3 s to
   end (alarm), and a second signal ends it at once.  NO when the pipe
   cannot be made. */
BOOL MBLifecycleCatchTermination(NSArray *modes, void (^quit)(int signal));

/* Arms the 3 s bound of an orderly quit that did not come from a signal
   (another Menu took over the display). */
void MBLifecycleBoundQuit(void);

/* Wires the above into MenuNext: signals and losing the display's Menu
   selection (the takeover, Q428) call -[NSApp terminate:] within the
   bound; the X thread moves the selection to its own connection when it
   starts.  Call before -[MBXThread start]. */
void MBLifecycleWatch(MBXThread *xThread);

/* Gives the pages malloc holds free back to the system.  glibc returns
   memory only from the top of each heap, so what a burst of allocations
   freed below a surviving object stays resident for the life of the
   process; the allocators of the BSDs give such pages back on their own,
   so there it does nothing. */
void MBLifecycleReleaseFreedMemory(void);

/* Calls release once the bar has been quiet for a while after activity
 * (the start, window switches, menus shown), so what the worker threads
 * and the main thread freed while working leaves the resident set.  One
 * one-shot timer at a time: while activity goes on it fires at most once
 * per quiet interval and finds the activity newer, and a quiet bar has no
 * timer at all, so idle wakeups do not change. */
@interface MBQuietMemoryRelease : NSObject

- (instancetype)initWithQuiet:(NSTimeInterval)quiet modes:(NSArray *)modes
                      release:(void (^)(void))release;

/* Cheap enough for every event: a clock read, and a timer only when none
   is waiting. */
- (void)noteActivity;

/* YES while a timer waits for the quiet. */
@property (nonatomic, readonly) BOOL pending;

@end

/* Keeps glibc to two malloc arenas.  Each thread that allocates gets an
   arena of its own up to eight per core, and the pages a worker thread
   (names, D-Bus, Distributed Objects, the status items' reads) leaves in
   its arena stay resident; two arenas are plenty for a program whose
   threads mostly wait.  Call first in main, before any thread starts.  Does
   nothing on the BSDs. */
void MBLifecycleLimitArenas(void);

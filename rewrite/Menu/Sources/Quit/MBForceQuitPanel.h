/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Force Quit Applications: the programs that own windows and the
 * processes that hog the machine, and SIGKILL for the one chosen, for
 * programs that no longer answer Quit (Q289-Q301).  Built on first use
 * (Q300).  While it is open one timer of 1 s (ARCHITECTURE.md section 7)
 * asks for the programs again and samples the process table, which takes
 * about 2 ms for 60 processes, on the main thread: no thread beyond the
 * three of ARCHITECTURE.md section 2. */
@interface MBForceQuitPanel : NSObject

+ (instancetype)sharedPanel;

/* Where the programs come from: called on the main thread, it hands the
   list ({"name", "pid"}, MBRunningApplications) to deliver, on the main
   thread, at once or later.  main.m points it at the X thread. */
@property (nonatomic, copy) void (^applicationsSource)(void (^deliver)(NSArray *applications));

/* The stand-ins of the tests: the caution alert (YES to go ahead) and
   kill(2) (0, else errno).  Default: NSAlert and SIGKILL. */
@property (nonatomic, copy) BOOL (^confirmForceQuit)(NSString *name);
@property (nonatomic, copy) int (^killProcess)(pid_t pid);

- (void)showPanel:(id)sender;

/* For the tests. */
@property (nonatomic, readonly) NSPanel *panel;
@property (nonatomic, readonly) NSTableView *tableView;
@property (nonatomic, readonly) NSButton *forceQuitButton;
/* The rows shown: "name", "pid", "detail", "application". */
@property (nonatomic, readonly, copy) NSArray *rows;
/* Replaces the process table's sampling: the hogs (ProcessHogMonitor's
   dictionaries) at each tick. */
@property (nonatomic, copy) NSArray *(^hogsSource)(void);
/* One tick of the open panel's timer. */
- (void)refresh;
- (void)forceQuit:(id)sender;

@end

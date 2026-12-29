/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#include <X11/Xlib.h>

@class MBMenuNode;

/* The search box under the bar (Command-Space, Search... in the system
 * menu): a field one menu row high at the bar's left, and below it the
 * results (MBSearchIndex) as a menu the theme draws.  Typing searches,
 * Up and Down move, Return chooses, Escape or turning to another program
 * closes it.  The box takes the keyboard without becoming the active
 * window, so closing it hands the keyboard back to the window that was in
 * front (Q305), unless the chosen result brings a program forward (Q306).
 * Main thread only. */
@interface MBSearchPanel : NSObject

/* The menus on the bar (top-level nodes, the system menu first): read when
   the box opens, searched again when they change while it is open. */
@property (nonatomic, copy) NSArray *menus;
/* Called with the node of a chosen result, after the box closed. */
@property (nonatomic, copy) void (^choose)(MBMenuNode *node);
/* Called with YES when the box takes the keyboard and NO when it lets
   go: the key grabs of the programs' menus would eat the typing (Q254). */
@property (nonatomic, copy) void (^keyboardTaken)(BOOL taken);
/* Runs a command on the X thread (MBXThread's -perform:), for the focus
   return; nil: none. */
@property (nonatomic, copy) void (^xCommand)(void (^command)(Display *display));

@property (nonatomic, readonly) BOOL isOpen;
/* The box, while it is open (for the tests). */
@property (nonatomic, readonly) NSWindow *box;
/* The results list, while it is shown (for the tests). */
@property (nonatomic, readonly) NSMenu *results;

/* Opens the box under barFrame (the bar window's frame), or closes it when
   it is open. */
- (void)toggleBelowBar:(NSRect)barFrame;
- (void)openBelowBar:(NSRect)barFrame;
- (void)close;

/* The X thread's focus report: another program's window became the
   active one (Q317). */
- (void)activeWindowChanged:(unsigned long)window pid:(pid_t)pid;

/* What typing query does (for the tests: the field's text is set and the
   search run at once). */
- (void)searchFor:(NSString *)query;
/* The highlighted row of the results, -1 for none; what Up, Down and
   Return do. */
- (NSInteger)highlightedRow;
- (void)moveHighlight:(NSInteger)step;
- (void)chooseHighlighted;

@end

/* Runs argv (argv[0] looked up in PATH) as a process of its own, so Menu
   never waits for it (Q332, Q393); NO when it could not start. */
BOOL MBSearchLaunch(NSArray *argv);

/* On the X thread: brings a program forward that runs executable and has
   no window (Terminal after its last window closed), among pids, the
   programs with menus of their own; opening it again only reaches the
   program, and the window manager keeps the previous one in front (Q016).
   Returns the pid asked for, 0 for none. */
pid_t MBSearchActivateWindowless(Display *display, NSString *executable, NSArray *pids);

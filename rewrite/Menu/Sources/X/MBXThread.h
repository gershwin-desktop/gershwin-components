/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <X11/Xlib.h>

/* What the X thread found out about the active window after it drained
 * the queued X events: one report per change (ARCHITECTURE.md section 5).
 * Immutable once posted. */
@interface MBFocusReport : NSObject
/* The active window, 0 for none, or for one that is not on screen yet or
   is no program window (Q055, Q058): "no decision yet". */
@property (nonatomic, readonly) unsigned long window;
/* Its record (MBXWindowRecord), nil for none. */
@property (nonatomic, readonly, copy) NSDictionary *record;
/* The records of the windows it is transient for, nearest first, at most
   four levels (Q043, Q044). */
@property (nonatomic, readonly, copy) NSArray *owners;
@property (nonatomic, readonly) pid_t activeApplication;
@property (nonatomic, readonly) unsigned long keyboardWindow;
- (instancetype)initWithWindow:(unsigned long)window record:(NSDictionary *)record
                        owners:(NSArray *)owners activeApplication:(pid_t)application
                keyboardWindow:(unsigned long)keyboard;
@end

@protocol MBXThreadDelegate <NSObject>
/* Called on the main thread. */
- (void)xThreadReportedFocus:(MBFocusReport *)report;
/* A window the thread watches was destroyed, or unmapped while it was
   not the active one (Q042). */
- (void)xThreadReportedWindowGone:(unsigned long)window;
@end

/* The keyboard side of the X thread (MBXGrabs): called on the X thread
   with its connection once the thread runs and again after the keyboard
   mapping changed, and with every key event read. */
@protocol MBXKeyHandler <NSObject>
- (void)attachDisplay:(Display *)display;
- (void)handleKeyEvent:(XKeyEvent *)event;
@end

/* The one X connection of Menu's own and the thread that owns it
 * (ARCHITECTURE.md section 2): it follows _NET_ACTIVE_WINDOW and
 * _ACTIVE_APPLICATION by PropertyNotify on the root (no polling, Q054),
 * watches the windows it reported for structure events only (Q056), and
 * runs commands other threads hand it between X events.  It waits in
 * poll() on its connection and a wake pipe, so stopping it needs no second
 * connection (Q059); results go to the main thread through a pipe the main
 * run loop watches. */
@interface MBXThread : NSObject

- (instancetype)initWithDelegate:(id<MBXThreadDelegate>)delegate;

/* The main run loop modes in which results are delivered (default: the
   default mode); set before start. */
@property (nonatomic, copy) NSArray *runLoopModes;

/* Gets the key events (key grabs and the keyboard grab); set before
   start. */
@property (nonatomic, strong) id<MBXKeyHandler> keyHandler;

/* Gets, on the X thread, the events the thread does not handle itself
   (another Menu taking the display's Menu selection, S10); set before
   start. */
@property (nonatomic, copy) void (^otherEvents)(XEvent *event);

/* Further descriptors to wait on beside the connection (the power key's
   input devices, which need no thread of their own); handler runs on the
   X thread with poll()'s revents for each that is ready and returns NO for
   one that is closed and no longer to be watched.  Set before start; at
   most 16. */
- (void)watchDescriptors:(NSArray *)descriptors
                 handler:(BOOL (^)(int fd, short revents))handler;

/* Opens the connection (DISPLAY), installs the error handler and starts the
   thread.  Call on the main thread, after AppKit opened its own
   connection.  NO when the display cannot be opened. */
- (BOOL)start;

/* On the main thread, after start: waits at most seconds for the
   thread's first focus report and delivers it, and what was posted before
   it, now instead of through the run loop, so the bar's first menus need
   not wait for the rest of Menu's start (R1).  NO when no report came in
   time; it is then delivered through the run loop as usual. */
- (BOOL)deliverFirstReportWithin:(NSTimeInterval)seconds;

/* Ends the thread and closes its connection; returns when it is gone. */
- (void)stop;

/* Runs command on the X thread with its connection, after the event being
   handled; never waits. */
- (void)perform:(void (^)(Display *display))command;

/* Runs block on the main thread through the event pipe; usable from any
   thread. */
- (void)postToMain:(void (^)(void))block;

@end

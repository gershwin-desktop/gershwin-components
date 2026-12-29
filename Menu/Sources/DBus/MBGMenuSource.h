/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <X11/Xlib.h>

@class MBDBus;
@class MBMenuNode;
@class MBGMenuSource;

@protocol MBGMenuSourceDelegate <NSObject>
/* On the main thread.  client is the program's unique bus name. */
- (void)gmenuSource:(MBGMenuSource *)source hasMenu:(MBMenuNode *)menu
          forWindow:(unsigned long)window client:(NSString *)client;
/* The window has no menus any more. */
- (void)gmenuSource:(MBGMenuSource *)source lostMenuOfWindow:(unsigned long)window
             client:(NSString *)client;
/* The program left the bus. */
- (void)gmenuSource:(MBGMenuSource *)source clientGone:(NSString *)client;
@end

/* The GMenu source (ARCHITECTURE.md section 4): programs that export a menu
 * bar over org.gtk.Menus, among them those in a sandbox, where no toolkit
 * module reaches.  The window's properties name the bus name and the
 * objects; they are read when a window without menus comes forward.  The
 * menus are read once and then follow the program's signals; a program
 * that leaves the bus takes its menus along (Q174).  Nothing is polled.
 * Everything runs on the main run loop with the bus. */
@interface MBGMenuSource : NSObject

- (instancetype)initWithBus:(MBDBus *)bus;

@property (nonatomic, weak) id<MBGMenuSourceDelegate> delegate;
/* The main run loop modes the X thread's answers come in (default: the
   default mode). */
@property (nonatomic, copy) NSArray *runLoopModes;
/* Runs a command on the X thread (MBXThread's -perform:). */
@property (nonatomic, copy) void (^xCommand)(void (^command)(Display *display));

- (void)start;

/* Looks for exported menus of a window that has none; they come through
   the delegate. */
- (void)requestMenuForWindow:(unsigned long)window;
- (void)windowGone:(unsigned long)window;

/* Runs the action behind an item of window's menus. */
- (void)activate:(MBMenuNode *)item forWindow:(unsigned long)window;

/* A submenu is about to open: a program that asked to hear of it (the
   "submenu-action", LibreOffice) brings its items and their states up to
   date only then.  It is told, given a moment, and what it changed comes
   through the delegate before this returns.  The waits are those of
   MBDBusMenuSource. */
- (void)openSubmenu:(MBMenuNode *)submenu forWindow:(unsigned long)window;
- (void)closeSubmenu:(MBMenuNode *)submenu forWindow:(unsigned long)window;

@end

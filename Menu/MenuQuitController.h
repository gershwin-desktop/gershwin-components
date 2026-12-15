/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The Quit Menu adds for a program whose menus have none (MenuQuitPolicy
 * has the rules): it reads the program's windows from the display and asks
 * each to close, as its close button would, so the program can still ask
 * about unsaved work.  It never kills a program; Force Quit is there for
 * one that does not end. */
@interface MenuQuitController : NSObject

+ (instancetype)sharedController;

/* The application menu to put after the system menu for the window's
   program, or nil when it is a terminal or Emacs, when the window cannot
   be read, or when its menus have a Quit already (unless the Quit stands
   in a first menu not named after the program, "File" in GIMP: then it
   moves into the menu returned until the bar shows another menu). */
- (NSMenuItem *)applicationMenuItemForWindow:(unsigned long)windowId menu:(NSMenu *)menu;

/* Whether the window's program gets an application menu from Menu at all
   (not GNUstep programs, not windows nothing names): for a program
   without menus of its own, it is the only one the bar shows. */
- (BOOL)addsApplicationMenuForWindow:(unsigned long)windowId;

/* The program filled menu anew (its items were exchanged): a Quit that
   came back in it moves to the application menu again. */
- (void)menuWasRefilled:(NSMenu *)menu;

/* Menu waits for the menus of a window that just came to the front (a
   program's D-Bus menus come a second or two after its window): until then
   Command-Q asks the window's program to quit, as the menu added once its
   menus are read would.  Not for GNUstep programs, terminals and Emacs. */
- (void)armForWindowAwaitingMenu:(unsigned long)windowId;

/* The bar shows no added menu any more: releases its key and puts a moved
   Quit back. */
- (void)forgetApplicationMenu;

/* Asks the windows of the program in front to close. */
- (void)quitFrontApplication:(id)sender;

@end

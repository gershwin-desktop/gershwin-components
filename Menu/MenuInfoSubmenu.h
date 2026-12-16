/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Programs written for GNUstep keep an "Info" submenu in their application
 * menu (Info Panel..., Preferences..., a program's own entries).  On the
 * desktop those items stand in the application menu itself, the first one
 * named "About <Name>", as every other program's do.  Pure, so it is tested
 * without the programs or a display; GNUStepMenuImporter applies it. */

/* Moves the items of the "Info" submenu of a program's application menu
   (the first menu of its bar, named after the program: name) into that menu
   where the Info item was, with a separator after the moved items (and before them unless they
   come first).  An item opening the info panel ("Info Panel...",
   "Info...") becomes "About <name>".  The items
   keep their actions, which say where they are in the program's own menu.
   Returns whether the menu changed; one without such a submenu stays as it
   is, so applying it again changes nothing. */
BOOL MenuInlineInfoSubmenu(NSMenu *applicationMenu, NSString *name);

/* Whether a label names the item that opens a program's info panel. */
BOOL MenuInfoLabelOpensInfoPanel(NSString *label);

/* Under the program's own theme a GNUstep program may send its bar the
   way GNUstep lays it out in a vertical menu: About, Info, Services, Hide
   and Quit in the bar itself, between File and Edit.  Only some themes
   gather them into an application menu before sending, and Menu must look
   the same under every theme, so Menu gathers them itself: every item of
   the bar without a submenu, and the Info and Services submenus, move in
   their order into the application menu, the first menu of the bar, named
   name.  An application menu already there (a menu with that name) is
   used and moved to the front; otherwise one is made.  Returns whether the
   bar changed; a bar with nothing to gather, or no name, stays as it is,
   so applying it again changes nothing. */
BOOL MenuGatherApplicationMenu(NSMenu *bar, NSString *name);

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class MBMenuNode;

/* normalizeMenu (ARCHITECTURE.md section 3): the one place for the menu
 * policies, applied to every value a source delivers, so nothing is put
 * back when the bar moves on (Q268, Q286).  Pure: values in, a new value
 * out; the source's value is never changed.  Two kinds of rules: those for
 * a program's first menu (the application menu it gathers), and the Quit
 * rules for the whole bar of the window shown.
 *
 * A program's menus are one root node: its title is the program's own
 * name for its main menu, its children are the bar's menus. */

/* The application menu of a program's bar, so its own items come first
   under its name (Q121): items the program left in the bar itself and its
   Info and Services submenus are gathered into the menu named after it
   (root's title), made at the front when there is none; a Quit kept in
   the first menu (File) moves there; and the Info submenu of that menu is
   flattened into it, its info panel item named "About <Name>". */
MBMenuNode *MBNormalizeProgramMenu(MBMenuNode *root);

/* What the bar shows of one registration: a native program's menus go
   through MBNormalizeProgramMenu; a DBusMenu root without a title gets
   "App Menu" (the bar's menu, never drawn); then MBRetitleFileMenu and
   the Quit rules for the window's record (MBApplyQuitPolicy).  record is nil for a program's own
   menus without a window: with no window there is nothing to close, so
   they are left alone. */
MBMenuNode *MBNormalizeMenuForBar(MBMenuNode *root, BOOL native, NSDictionary *record,
                                  NSString *name);

/* The Quit rules for the program of a window record
   (keys of MenuQuitPolicy.h), named name: menus with a Quit anywhere keep
   it, except a Quit in a first menu that is not named after the program
   (GIMP's File), which moves into an application menu made at the front
   as "Quit <Name>" (Q285); menus without one get the added application
   menu (Q266).  GNUstep programs, windows nothing names and, for the move,
   terminals get neither (Q272-Q275). */
MBMenuNode *MBApplyQuitPolicy(MBMenuNode *root, NSDictionary *record, NSString *name);

/* The German File menu is called "Ablage" on this desktop, whatever the
   program calls it (Q451).  Only menus of the bar itself: a submenu or an
   item called "Datei" means a file. */
MBMenuNode *MBRetitleFileMenu(MBMenuNode *root);

/* The application menu Menu adds for a window record: named name, with
   "Quit <Name>" whose token {"quit": record} closes the program's windows,
   on Command-Q when key. */
MBMenuNode *MBAddedApplicationMenu(NSDictionary *record, NSString *name, BOOL key);

/* Whether an item of menus quits, at most eight submenus deep (Q271). */
BOOL MBMenusHaveQuit(NSArray *menus);

/* The single rules, for the tests (each returns its input when nothing
   changes). */
MBMenuNode *MBGatherApplicationMenu(MBMenuNode *root, NSString *name);
MBMenuNode *MBMoveQuitToApplicationMenu(MBMenuNode *root, NSString *name);
/* An application menu node with its Info submenu flattened. */
MBMenuNode *MBInlineInfoSubmenu(MBMenuNode *applicationMenu, NSString *name);

/* Whether a label names the item that opens a program's info panel
   ("Info Panel...", "Info...", "About..."). */
BOOL MBLabelOpensInfoPanel(NSString *label);

/* Whether an item quits: its label (MenuQuitLabelMeansQuit), or Command-Q
   or Control-Q without Shift. */
BOOL MBNodeIsQuit(MBMenuNode *node);

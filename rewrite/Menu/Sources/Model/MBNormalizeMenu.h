/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class MBMenuNode;

/* normalizeMenu (ARCHITECTURE.md section 3, PLAN candidate 7): the one
 * place for the menu policies, applied to every value a source delivers,
 * so nothing is put back when the bar moves on (Q268, Q286).  Pure: values
 * in, a new value out; the source's value is never changed.  Slice S3
 * brings what the old Menu does to a program's first menu (GNUStepMenu-
 * Importer with MenuInfoSubmenu); the Quit rules of S6 join here.
 *
 * A program's menus are one root node: its title is the program's own
 * name for its main menu, its children are the bar's menus. */

/* The application menu of a program's bar, as the old Menu makes it
   (MenuInfoSubmenu): items the program left in the bar itself and its
   Info and Services submenus are gathered into the menu named after it
   (root's title), made at the front when there is none; a Quit kept in
   the first menu (File) moves there; and the Info submenu of that menu is
   flattened into it, its info panel item named "About <Name>". */
MBMenuNode *MBNormalizeProgramMenu(MBMenuNode *root);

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

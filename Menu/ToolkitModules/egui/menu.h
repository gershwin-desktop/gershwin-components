/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef GAD_EGUI_MENU_H
#define GAD_EGUI_MENU_H

#import <Foundation/Foundation.h>
#include "gad.h"

/* How the user's choice of an item reaches the program. */
typedef enum
{
  GadEguiRunCommand, /* the server runs it, with GadEguiInvokeParams() */
  GadEguiPressKeys,  /* the item's own shortcut, as key events to the window */
  GadEguiOpenMenu    /* open the menu inside the window, where the user picks it */
} GadEguiRoute;

/* The menu tree for the rows of the reply to ui.menu.list or
   engine.commands, NULL when they are
   no menu.  An item's widget is its row, see GadEguiRowForWidget(). */
GadNode *GadEguiTreeForRows(NSArray *rows);
NSDictionary *GadEguiRowForWidget(void *widget);

GadEguiRoute GadEguiRouteForRow(NSDictionary *row);
NSDictionary *GadEguiInvokeParams(NSDictionary *row);
/* Returns 1 and the GDK key and modifiers when the row has a usable shortcut. */
int GadEguiShortcut(NSDictionary *row, unsigned *keyval, unsigned *mods);

#endif

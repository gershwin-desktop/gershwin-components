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
  GadEguiRunCommand, /* the server runs it, with GadEguiRunRequest() */
  GadEguiPressKeys,  /* the item's own shortcut, as key events to the window */
  GadEguiOpenMenu    /* open the menu inside the window, where the user picks it */
} GadEguiRoute;

/* What differs between the programs, see kPrograms in menu.m. */
typedef struct GadEguiProgram GadEguiProgram;
const GadEguiProgram *GadEguiProgramNamed(const char *name);
/* Pixels at the top of the program's window that hold nothing but its menu bar
   and what the title bar shows too, from its answer to GadEguiScaleRequest; 0
   when there is more in that row, which then has to stay. */
NSDictionary *GadEguiScaleRequest(const GadEguiProgram *program);
uint32_t GadEguiRedundantTop(const GadEguiProgram *program, id result);

/* The request that lists the menus, and those that tell what is switched on.
   A request is a dictionary with "method" and "params". */
NSDictionary *GadEguiListRequest(const GadEguiProgram *program);
NSArray *GadEguiStateRequests(const GadEguiProgram *program);
/* What to ask for once when the program was started without a file, nil for
   nothing: with its server on, a program can leave out its start screen. */
NSDictionary *GadEguiStartRequest(const GadEguiProgram *program);
/* NO for a server that refuses to be given a token. */
BOOL GadEguiNeedsToken(const GadEguiProgram *program);

/* The menu tree for the rows of the reply to the list request, NULL when they
   are no menu.  states holds the results of the state requests in their order,
   NSNull for one that failed.  An item's widget is its row, see
   GadEguiRowForWidget(). */
GadNode *GadEguiTreeForRows(const GadEguiProgram *program, NSArray *rows, NSArray *states);
NSDictionary *GadEguiRowForWidget(void *widget);

GadEguiRoute GadEguiRouteForRow(NSDictionary *row);
/* The request that runs the row's command, nil when it names none. */
NSDictionary *GadEguiRunRequest(const GadEguiProgram *program, NSDictionary *row);
/* Returns 1 and the GDK key and modifiers when the row has a usable shortcut. */
int GadEguiShortcut(NSDictionary *row, unsigned *keyval, unsigned *mods);

#endif

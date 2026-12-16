/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What the search under the menu bar lists for a query, and how the list
 * is laid out; Foundation only, so every rule is tested without a display. */

/* The rows of the results before which a separator goes: between results
   of different groups ("menu", "app", "command", "path", "index"), and
   between menu results of different top-level menus.  groups and topMenus
   hold one string per result, in the order shown. */
NSIndexSet *ActionSearchSeparatorRows(NSArray *groups, NSArray *topMenus);

/* The paths a path query (starting with "/", "~" or ".") completes to: for
   a query ending in a slash, the entries of that folder; else the entries
   of the folder it is in whose names start with its last part, case
   ignored.  contents lists a folder. */
NSArray *ActionSearchPathCompletions(NSString *query, NSArray *(^contents)(NSString *folder));

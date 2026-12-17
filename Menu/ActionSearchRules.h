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

/* The commands of the folders of path (a PATH value) whose names start with
   query (lowercase), as full paths, at most limit, leaving out the names in
   excluded.  A name found in two folders is the first folder's, as in a
   shell; that also keeps one of a command reached through folders that are
   links of each other (/bin and /usr/bin).  contents lists a folder,
   isCommand tells an executable file. */
NSArray *ActionSearchPathCommands(NSString *path, NSString *query, NSArray *excluded,
                                  NSUInteger limit,
                                  NSArray *(^contents)(NSString *folder),
                                  BOOL (^isCommand)(NSString *file));

/* The width of the search box once the results list below it is shown,
   in window units: the list's width when the list is wider than the box,
   else the box's.  A list is never narrower than the box, its own border
   (listBorder) and, rounded, one point (pointWidth, two units at scale 2);
   a list only that much wider widens nothing, or the box would grow at
   every key. */
CGFloat ActionSearchBoxWidthForList(CGFloat boxWidth, CGFloat listWidth,
                                    CGFloat listBorder, CGFloat pointWidth);

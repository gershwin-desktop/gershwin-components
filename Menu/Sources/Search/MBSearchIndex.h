/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class MBMenuNode;

/* What the search finds for a query (Command-Space, ARCHITECTURE.md
 * section 8, Module "Search"): the items of the menus on the bar ranked by
 * how well their titles match, and, when the menus hold little, programs to
 * run and paths to go to.  Pure: the folders are read by the caller
 * (MBSearchProgramsScan) or through the blocks given, so every rule is
 * tested without a display or a disk. */

/* At most this many results (Q324). */
extern const NSUInteger MBSearchMaxResults;

/* A result.  Every result carries the node it chooses: a menu item's own
   node, or one with the token {"open": path} (an application, a folder or
   a file, opened in a process of its own) or {"run": argv} (a command). */
@interface MBSearchResult : NSObject
/* What the row shows: the menu path ("File \u25B7 Open..."), the program's
   name or the path. */
@property (nonatomic, readonly, copy) NSString *title;
@property (nonatomic, readonly, strong) MBMenuNode *node;
/* Results of one group stand together, separated from the next group:
   "menu", "app", "entry", "command", "path", "file" (Q329). */
@property (nonatomic, readonly, copy) NSString *group;
/* For a menu result, the top-level menu it is in (menu results are also
   separated by it). */
@property (nonatomic, readonly, copy) NSString *topMenu;
@property (nonatomic, readonly) BOOL enabled;
/* Choosing it brings a program forward, so the keyboard is not handed
   back to the window that was in front (Q306). */
@property (nonatomic, readonly) BOOL bringsProgramForward;
@end

/* The programs the search offers to run: application bundles ({"name",
   "path"}) of the top level of the applications folders, desktop entries
   ({"name", "argv"}) and the commands of PATH ({"name", "path"}), each
   list in the order to offer it. */
@interface MBSearchPrograms : NSObject
@property (nonatomic, copy) NSArray *applications;
@property (nonatomic, copy) NSArray *entries;
@property (nonatomic, copy) NSArray *commands;
@end

/* The items of menus (top-level nodes, the system menu first) the search
   ranks, in menu order: every leaf with a token, by its path; separators,
   submenus themselves and Menu's own Search item are left out (Q322). */
NSArray *MBSearchMenuEntries(NSArray *menus);

/* The command line of a desktop entry's Exec value: quoted arguments
   joined, the field codes (%f, %U, ...) left out, %% kept as %. */
NSArray *MBSearchExecArguments(NSString *exec);

/* The results for query: the menu entries whose title starts with it,
   then those with a word starting with it, then those whose title contains
   it, then those whose path does, menu order within a rank (Q324); when
   that gives fewer than 3, programs to run whose names start with it
   (applications, desktop entries, commands), or for a path (starting with
   "/", "~" or ".") the entries of its folder that start with its last
   part, folders enabled (Q325, Q326).  At most MBSearchMaxResults.
   contents lists a folder, isDirectory tells a folder. */
NSArray *MBSearchResults(NSArray *entries, NSString *query, MBSearchPrograms *programs,
                         NSArray *(^contents)(NSString *folder),
                         BOOL (^isDirectory)(NSString *path));

/* Whether the file search (the metadata index) runs for query: when the
   menus gave fewer than 3 results and the query has 2 characters or more
   (Q325, Q327). */
BOOL MBSearchWantsFiles(NSArray *results, NSString *query);

/* results with the files the metadata index found appended (those not
   there yet), at most MBSearchMaxResults. */
NSArray *MBSearchResultsWithFiles(NSArray *results, NSArray *paths);

/* The rows of the results list: at most maxRows results, with NSNull for
   a separator between groups and between the top-level menus of menu
   results (Q329). */
NSArray *MBSearchRows(NSArray *results, NSUInteger maxRows);

/* The enabled result row after (step 1) or before (step -1) current,
   around the end (Q313); -1 when there is none.  current -1: from the
   start or the end. */
NSInteger MBSearchStep(NSArray *rows, NSInteger current, NSInteger step);

/* Reads the programs: applications in appFolders, desktop entries in
   entryFolders (the first of a file name wins, hidden ones and those not
   shown in menus left out), commands in the PATH folders. */
MBSearchPrograms *MBSearchProgramsScan(NSArray *appFolders, NSArray *entryFolders, NSString *path);

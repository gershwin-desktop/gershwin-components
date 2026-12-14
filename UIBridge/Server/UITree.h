/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The widget tree an application reports through UIBridge, as parsed from
 * its JSON: dictionaries with "object_id", "class", "title" or "string",
 * "tag", "hidden", "screen_frame" and the children under "windows",
 * "contentView" and "subviews".  Kept apart from the server's request loop
 * so the tests can check the searches and the change list without an
 * application. */

/* The changes from oldTree to newTree: property_change events for enabled,
 * hidden, title, string and frame, window_added/window_removed and
 * view_added/view_removed, following children by their object_id. */
NSArray *UITreeChanges(NSDictionary *oldTree, NSDictionary *newTree);

/* The first node, depth first, whose class contains cls, whose title (or
 * string) contains title, both ignoring case, and whose tag equals tag;
 * criteria that are nil are not checked, and with none given nothing
 * matches. */
NSDictionary *UITreeFindObject(id tree, NSString *cls, NSString *title, NSNumber *tag);

/* Every node matching as for UITreeFindObject, in depth-first order; with
 * visibleOnly, hidden nodes and everything inside them are skipped. */
NSArray *UITreeFindWidgets(id tree, NSString *cls, NSString *text, NSNumber *tag, BOOL visibleOnly);

/* The innermost visible node whose screen_frame contains the point, from
 * the whole tree of an application or from any node in it; of overlapping
 * siblings the last, which is drawn on top.  The point is in the
 * coordinates of screen_frame, with the origin at the bottom left. */
NSDictionary *UITreeWidgetAtPoint(id tree, NSPoint point);

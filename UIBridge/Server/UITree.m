/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "UITree.h"

static void DiffCollection(NSArray *oldArr, NSArray *newArr, NSString *type, NSMutableArray *results)
{
    NSMutableSet *oldIDs = [NSMutableSet set];
    for (NSDictionary *d in oldArr) [oldIDs addObject:d[@"object_id"]];

    NSMutableSet *newIDs = [NSMutableSet set];
    for (NSDictionary *d in newArr) [newIDs addObject:d[@"object_id"]];

    // New items
    for (NSDictionary *d in newArr) {
        if (![oldIDs containsObject:d[@"object_id"]]) {
            [results addObject:@{
                @"type": [NSString stringWithFormat:@"%@_added", type],
                @"object": d
            }];
        }
    }

    // Removed items
    for (NSDictionary *d in oldArr) {
        if (![newIDs containsObject:d[@"object_id"]]) {
            [results addObject:@{
                @"type": [NSString stringWithFormat:@"%@_removed", type],
                @"object_id": d[@"object_id"],
                @"class": d[@"class"],
                @"title": d[@"title"] ?: @""
            }];
        }
    }
}

static void DiffNode(NSDictionary *oldNode, NSDictionary *newNode, NSString *path, NSMutableArray *results)
{
    NSString *objID = newNode[@"object_id"];
    NSString *cls = newNode[@"class"];

    // Check basic props
    NSArray *props = @[@"enabled", @"hidden", @"title", @"string", @"frame"];
    for (NSString *p in props) {
        id oldVal = oldNode[p];
        id newVal = newNode[p];
        if (newVal && ![newVal isEqual:oldVal]) {
            [results addObject:@{
                @"type": @"property_change",
                @"object_id": objID,
                @"class": cls,
                @"property": p,
                @"old": oldVal ?: [NSNull null],
                @"new": newVal
            }];
        }
    }

    // Check windows (if root)
    if (newNode[@"windows"]) {
        NSArray *oldWins = oldNode[@"windows"] ?: @[];
        NSArray *newWins = newNode[@"windows"] ?: @[];
        DiffCollection(oldWins, newWins, @"window", results);
    }

    // Check subviews
    if (newNode[@"subviews"]) {
        NSArray *oldViews = oldNode[@"subviews"] ?: @[];
        NSArray *newViews = newNode[@"subviews"] ?: @[];
        DiffCollection(oldViews, newViews, @"view", results);
    }

    // Recurse subviews by matching object_ids
    if (newNode[@"subviews"] && oldNode[@"subviews"]) {
        for (NSDictionary *newSub in newNode[@"subviews"]) {
            NSString *sid = newSub[@"object_id"];
            for (NSDictionary *oldSub in oldNode[@"subviews"]) {
                if ([oldSub[@"object_id"] isEqualToString:sid]) {
                    DiffNode(oldSub, newSub, [path stringByAppendingFormat:@"/%@", sid], results);
                    break;
                }
            }
        }
    }

    // Recurse windows
    if (newNode[@"windows"] && oldNode[@"windows"]) {
        for (NSDictionary *newWin in newNode[@"windows"]) {
            NSString *wid = newWin[@"object_id"];
            for (NSDictionary *oldWin in oldNode[@"windows"]) {
                if ([oldWin[@"object_id"] isEqualToString:wid]) {
                    DiffNode(oldWin, newWin, [path stringByAppendingFormat:@"/%@", wid], results);
                    break;
                }
            }
        }
    }

    // Recurse contentView
    if (newNode[@"contentView"] && oldNode[@"contentView"]) {
        DiffNode(oldNode[@"contentView"], newNode[@"contentView"],
                 [path stringByAppendingString:@"/contentView"], results);
    }
}

NSArray *UITreeChanges(NSDictionary *oldTree, NSDictionary *newTree)
{
    NSMutableArray *changes = [NSMutableArray array];
    DiffNode(oldTree, newTree, @"", changes);
    return changes;
}

static BOOL NodeMatches(NSDictionary *node, NSString *cls, NSString *title, NSNumber *tag)
{
    BOOL match = YES;
    if (cls && [node[@"class"] rangeOfString:cls options:NSCaseInsensitiveSearch].location == NSNotFound) match = NO;
    if (tag && (!node[@"tag"] || ![node[@"tag"] isEqual:tag])) match = NO;
    if (title) {
        NSString *nodeTitle = node[@"title"] ?: node[@"string"];
        if (!nodeTitle || [nodeTitle rangeOfString:title options:NSCaseInsensitiveSearch].location == NSNotFound) match = NO;
    }
    return match && (cls || title || tag);
}

NSDictionary *UITreeFindObject(id node, NSString *cls, NSString *title, NSNumber *tag)
{
    if (![node isKindOfClass:[NSDictionary class]]) return nil;

    if (NodeMatches(node, cls, title, tag)) return node;

    // Recurse subviews
    for (id sub in node[@"subviews"]) {
        id found = UITreeFindObject(sub, cls, title, tag);
        if (found) return found;
    }
    // Recurse windows if node is root
    for (id win in node[@"windows"]) {
        id found = UITreeFindObject(win, cls, title, tag);
        if (found) return found;
    }
    // Recurse contentView
    if (node[@"contentView"]) {
        id found = UITreeFindObject(node[@"contentView"], cls, title, tag);
        if (found) return found;
    }

    return nil;
}

static void FindWidgets(id node, NSString *cls, NSString *text, NSNumber *tag, BOOL visibleOnly,
                        NSMutableArray *results)
{
    if (![node isKindOfClass:[NSDictionary class]]) return;

    if (visibleOnly && [node[@"hidden"] boolValue]) return;

    if (NodeMatches(node, cls, text, tag)) {
        [results addObject:node];
    }

    // Recurse
    for (id sub in node[@"subviews"]) FindWidgets(sub, cls, text, tag, visibleOnly, results);
    for (id win in node[@"windows"]) FindWidgets(win, cls, text, tag, visibleOnly, results);
    if (node[@"contentView"]) FindWidgets(node[@"contentView"], cls, text, tag, visibleOnly, results);
}

NSArray *UITreeFindWidgets(id tree, NSString *cls, NSString *text, NSNumber *tag, BOOL visibleOnly)
{
    NSMutableArray *results = [NSMutableArray array];
    FindWidgets(tree, cls, text, tag, visibleOnly, results);
    return results;
}

static NSDictionary *WidgetAtPointIn(NSArray *nodes, NSPoint p)
{
    // Later siblings are drawn over earlier ones, so they are asked first.
    for (id node in [nodes reverseObjectEnumerator]) {
        NSDictionary *found = UITreeWidgetAtPoint(node, p);
        if (found) {
            return found;
        }
    }
    return nil;
}

NSDictionary *UITreeWidgetAtPoint(id node, NSPoint p)
{
    if (![node isKindOfClass:[NSDictionary class]]) return nil;
    if ([node[@"hidden"] boolValue]) return nil;

    NSString *frameStr = node[@"screen_frame"];
    if (frameStr && !NSPointInRect(p, NSRectFromString(frameStr))) {
        return nil;
    }
    // The innermost node wins; the application at the root has no frame of
    // its own, so a node without one only passes the point on.
    NSDictionary *found = WidgetAtPointIn(node[@"subviews"], p);
    if (!found && node[@"contentView"]) {
        found = UITreeWidgetAtPoint(node[@"contentView"], p);
    }
    if (!found) {
        found = WidgetAtPointIn(node[@"windows"], p);
    }
    if (found) {
        return found;
    }
    return frameStr ? node : nil;
}

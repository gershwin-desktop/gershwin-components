/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GTKActionTarget.h"

/* gedit before GTK published its window path on the window. */
static NSString *const kGeditMenuPrefix = @"/org/gnome/gedit/menus/";

void GTKActionTargetResolve(NSString *action,
                            NSString *menuPath,
                            NSString *applicationPath,
                            NSString *windowPath,
                            NSString **nameOut,
                            NSString **pathOut)
{
    NSString *name = action;
    NSString *path = menuPath;
    BOOL gedit = [menuPath hasPrefix:kGeditMenuPrefix];

    if ([action hasPrefix:@"unity."]) {
        /* appmenu-gtk-module exports these on the menu path itself. */
        name = [action substringFromIndex:6];
    } else if ([action hasPrefix:@"app."]) {
        name = [action substringFromIndex:4];
        if ([applicationPath length] > 0) {
            path = applicationPath;
        } else if (gedit) {
            path = @"/org/gnome/gedit";
        }
    } else if ([action hasPrefix:@"win."]) {
        name = [action substringFromIndex:4];
        if ([windowPath length] > 0) {
            path = windowPath;
        } else if (gedit) {
            path = @"/org/gnome/gedit/window/1";
        } else if ([menuPath hasPrefix:@"/com/canonical/menu/"]) {
            path = @"/org/appmenu/gtk/window/0";
        }
    } else if ([applicationPath length] > 0) {
        path = applicationPath;
    } else if (gedit) {
        path = @"/org/gnome/gedit/window/1";
    }

    if (nameOut != NULL) {
        *nameOut = name;
    }
    if (pathOut != NULL) {
        *pathOut = path;
    }
}

/* appmenu-gtk-module names actions after the items' labels, which may hold
   anything; it never uses GTK's notation. */
static BOOL MayHoldTarget(NSString *action)
{
    return ![action hasPrefix:@"unity."];
}

NSString *GTKActionNameWithTarget(NSString *action, id target)
{
    if ([target isKindOfClass:[NSString class]]) {
        return [NSString stringWithFormat:@"%@::%@", action, target];
    }
    if ([target isKindOfClass:[NSNumber class]]) {
        const char *type = [target objCType];
        if (strcmp(type, @encode(BOOL)) == 0) {
            return [NSString stringWithFormat:@"%@(%@)", action,
                    [target boolValue] ? @"true" : @"false"];
        }
        /* Not only int's own type: GNUstep keeps small integers as long long */
        if (strcmp(type, @encode(double)) != 0 && strcmp(type, @encode(float)) != 0) {
            return [NSString stringWithFormat:@"%@(%d)", action, [target intValue]];
        }
    }
    return action;
}

void GTKActionSplitTarget(NSString *actionWithTarget, NSString **actionOut, id *targetOut)
{
    NSString *action = actionWithTarget;
    id target = nil;
    NSRange colons = [actionWithTarget rangeOfString:@"::"];
    NSRange open = [actionWithTarget rangeOfString:@"("];

    if (!MayHoldTarget(actionWithTarget)) {
        colons = NSMakeRange(NSNotFound, 0);
        open = colons;
    }
    if (colons.location != NSNotFound && colons.length > 0) {
        action = [actionWithTarget substringToIndex:colons.location];
        target = [actionWithTarget substringFromIndex:NSMaxRange(colons)];
    } else if (open.location != NSNotFound && open.length > 0
               && [actionWithTarget hasSuffix:@")"]) {
        NSRange inside = NSMakeRange(NSMaxRange(open),
                                     [actionWithTarget length] - NSMaxRange(open) - 1);
        NSString *value = [actionWithTarget substringWithRange:inside];
        action = [actionWithTarget substringToIndex:open.location];
        if ([value isEqualToString:@"true"] || [value isEqualToString:@"false"]) {
            target = [NSNumber numberWithBool:[value isEqualToString:@"true"]];
        } else {
            target = [NSNumber numberWithInt:[value intValue]];
        }
    }
    if (actionOut != NULL) {
        *actionOut = action;
    }
    if (targetOut != NULL) {
        *targetOut = target;
    }
}

NSDictionary *GTKActionDescriptions(id reply)
{
    if (![reply isKindOfClass:[NSArray class]]) {
        return nil;
    }
    NSMutableDictionary *descriptions = [NSMutableDictionary dictionary];
    for (id entry in (NSArray *)reply) {
        if ([entry isKindOfClass:[NSDictionary class]]) {
            [descriptions addEntriesFromDictionary:entry];
        }
    }
    return descriptions;
}

BOOL GTKActionItemIsEnabled(NSArray *description)
{
    return [description isKindOfClass:[NSArray class]] && [description count] > 0
        && [[description objectAtIndex:0] isKindOfClass:[NSNumber class]]
        && [[description objectAtIndex:0] boolValue];
}

BOOL GTKActionItemIsOn(NSArray *description, id target)
{
    if (![description isKindOfClass:[NSArray class]] || [description count] < 3
        || ![[description objectAtIndex:2] isKindOfClass:[NSArray class]]) {
        return NO;
    }
    id state = [[description objectAtIndex:2] firstObject];
    if (target != nil) {
        return [state isEqual:target];
    }
    return [state isKindOfClass:[NSNumber class]]
        && strcmp([state objCType], @encode(BOOL)) == 0 && [state boolValue];
}

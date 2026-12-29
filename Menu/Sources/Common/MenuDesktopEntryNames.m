/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuDesktopEntryNames.h"
#import "MenuQuitPolicy.h"

NSDictionary *MenuDesktopEntryFields(NSString *text)
{
    if (![text isKindOfClass:[NSString class]]) {
        return nil;
    }
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    BOOL inEntry = NO;
    NSString *normalized = [text stringByReplacingOccurrencesOfString:@"\r" withString:@""];
    for (NSString *rawLine in [normalized componentsSeparatedByString:@"\n"]) {
        NSString *line = [rawLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([line hasPrefix:@"["]) {
            /* Only the main group; actions have names of their own. */
            if (inEntry) {
                break;
            }
            inEntry = [line isEqualToString:@"[Desktop Entry]"];
            continue;
        }
        if (!inEntry || [line hasPrefix:@"#"]) {
            continue;
        }
        NSRange equals = [line rangeOfString:@"="];
        if (equals.location == NSNotFound) {
            continue;
        }
        NSString *key = [[line substringToIndex:equals.location]
                          stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSString *value = [[line substringFromIndex:NSMaxRange(equals)]
                            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([fields objectForKey:key] == nil) {
            [fields setObject:value forKey:key];
        }
    }
    NSString *type = [fields objectForKey:@"Type"];
    NSString *name = [fields objectForKey:@"Name"];
    if (!inEntry || [name length] == 0 || (type != nil && ![type isEqualToString:@"Application"])
        || [[fields objectForKey:@"Hidden"] isEqualToString:@"true"]) {
        return nil;
    }
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithObject:name forKey:@"Name"];
    NSString *wmClass = [fields objectForKey:@"StartupWMClass"];
    if ([wmClass length] > 0) {
        [result setObject:wmClass forKey:@"StartupWMClass"];
    }
    return result;
}

static NSArray *FoldedWindowNames(NSString *instanceName, NSString *className)
{
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *name in @[ className ?: @"", instanceName ?: @"" ]) {
        NSString *folded = MenuQuitFoldedName(name);
        if ([folded length] > 0) {
            [names addObject:folded];
        }
    }
    return names;
}

NSDictionary *MenuDesktopEntryForWindow(NSString *instanceName, NSString *className,
                                        NSArray *entries)
{
    NSArray *names = FoldedWindowNames(instanceName, className);
    if ([names count] == 0) {
        return nil;
    }
    /* What the entry says of the window outranks its file name. */
    for (NSString *name in names) {
        for (NSDictionary *entry in entries) {
            if ([MenuQuitFoldedName([entry objectForKey:@"StartupWMClass"]) isEqualToString:name]) {
                return entry;
            }
        }
    }
    for (NSString *name in names) {
        for (NSDictionary *entry in entries) {
            NSString *file = [entry objectForKey:@"file"];
            if (![file isKindOfClass:[NSString class]]) {
                continue;
            }
            NSString *last = [[file componentsSeparatedByString:@"."] lastObject];
            if ([MenuQuitFoldedName(file) isEqualToString:name]
                || ([file rangeOfString:@"."].location != NSNotFound
                    && [MenuQuitFoldedName(last) isEqualToString:name])) {
                return entry;
            }
        }
    }
    return nil;
}

NSString *MenuDesktopEntryShortName(NSString *name, NSArray *windowNames)
{
    if ([name length] == 0) {
        return name;
    }
    NSString *trimmed = name;
    NSRange open = [trimmed rangeOfString:@" (" options:NSBackwardsSearch];
    if (open.location != NSNotFound && open.location > 0 && [trimmed hasSuffix:@")"]) {
        trimmed = [trimmed substringToIndex:open.location];
    }
    NSMutableArray *folded = [NSMutableArray array];
    for (NSString *windowName in windowNames) {
        NSString *f = MenuQuitFoldedName(windowName);
        if ([f length] > 0) {
            [folded addObject:f];
        }
    }
    NSArray *words = [[trimmed componentsSeparatedByString:@" "]
                       filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
    if ([words count] < 2 || [folded count] == 0) {
        return trimmed;
    }
    for (NSUInteger n = 1; n < [words count]; n++) {
        NSString *lead = [[words subarrayWithRange:NSMakeRange(0, n)] componentsJoinedByString:@" "];
        if ([folded containsObject:MenuQuitFoldedName(lead)]) {
            return lead;
        }
    }
    NSMutableString *initials = [NSMutableString string];
    for (NSString *word in words) {
        [initials appendString:[[word substringToIndex:1] uppercaseString]];
    }
    if ([folded containsObject:[initials lowercaseString]]) {
        return initials;
    }
    return trimmed;
}

NSArray *MenuDesktopEntryDirectories(NSDictionary *environment, NSString *home)
{
    NSMutableArray *dirs = [NSMutableArray array];
    NSString *dataHome = [environment objectForKey:@"XDG_DATA_HOME"];
    if ([dataHome length] == 0 && [home length] > 0) {
        dataHome = [home stringByAppendingPathComponent:@".local/share"];
    }
    NSMutableArray *roots = [NSMutableArray array];
    if ([dataHome length] > 0) {
        [roots addObject:dataHome];
    }
    NSString *dataDirs = [environment objectForKey:@"XDG_DATA_DIRS"];
    if ([dataDirs length] == 0) {
        dataDirs = @"/usr/local/share:/usr/share";
    }
    [roots addObjectsFromArray:[dataDirs componentsSeparatedByString:@":"]];
    if ([dataHome length] > 0) {
        [roots addObject:[dataHome stringByAppendingPathComponent:@"flatpak/exports/share"]];
    }
    [roots addObject:@"/var/lib/flatpak/exports/share"];
    for (NSString *root in roots) {
        if ([root length] == 0) {
            continue;
        }
        NSString *dir = [[root stringByStandardizingPath] stringByAppendingPathComponent:@"applications"];
        if (![dirs containsObject:dir]) {
            [dirs addObject:dir];
        }
    }
    return dirs;
}

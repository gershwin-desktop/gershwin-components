/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuItemsFolder.h"

NSString *const MenuItemsTitleKey = @"title";
NSString *const MenuItemsPathKey = @"path";
NSString *const MenuItemsChildrenKey = @"children";

/* A menu of hundreds of items is no shortcut any more, and a folder of
   thousands (a link to /usr/bin) must not stall the menu bar. */
static const NSUInteger MenuItemsPerFolder = 100;

NSString *MenuItemsFolderPath(void)
{
    return [[NSHomeDirectory() stringByAppendingPathComponent:@"Library"]
            stringByAppendingPathComponent:@"Menu Items"];
}

/* Directories that open as one thing rather than show their contents. */
static BOOL IsBundle(NSString *name)
{
    static NSSet *extensions;
    if (extensions == nil) {
        extensions = [NSSet setWithObjects:@"app", @"bundle", @"prefPane",
                      @"service", @"framework", @"plugin", @"rtfd", nil];
    }
    return [extensions containsObject:[name pathExtension]];
}

static NSString *TitleForName(NSString *name)
{
    /* Applications are known by their names, as in the Applications menu. */
    if ([[name pathExtension] isEqualToString:@"app"]) {
        return [name stringByDeletingPathExtension];
    }
    return name;
}

static NSArray *Scan(NSString *folder, NSUInteger depthLeft,
                     NSFileManager *fm)
{
    NSArray *names = [fm contentsOfDirectoryAtPath:folder error:NULL];
    if (names == nil) {
        return nil;
    }
    NSMutableArray *entries = [NSMutableArray array];
    for (NSString *name in names) {
        if ([name hasPrefix:@"."]) {
            continue;
        }
        NSString *path = [folder stringByAppendingPathComponent:name];
        BOOL isDirectory = NO;
        /* Follows links, so one that leads nowhere is not there. */
        if (![fm fileExistsAtPath:path isDirectory:&isDirectory]) {
            continue;
        }
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        entry[MenuItemsTitleKey] = TitleForName(name);
        entry[MenuItemsPathKey] = path;
        if (isDirectory && !IsBundle(name) && depthLeft > 0) {
            entry[MenuItemsChildrenKey] =
                Scan(path, depthLeft - 1, fm) ?: @[];
        }
        [entries addObject:entry];
    }
    [entries sortUsingComparator:^NSComparisonResult(NSDictionary *a,
                                                     NSDictionary *b) {
        /* Lowercased by hand: the numeric comparison drops
           NSCaseInsensitiveSearch here. */
        NSComparisonResult order =
            [[a[MenuItemsTitleKey] lowercaseString]
             compare:[b[MenuItemsTitleKey] lowercaseString]
             options:NSNumericSearch];
        if (order != NSOrderedSame) {
            return order;
        }
        return [a[MenuItemsTitleKey] compare:b[MenuItemsTitleKey]];
    }];
    if ([entries count] > MenuItemsPerFolder) {
        [entries removeObjectsInRange:
            NSMakeRange(MenuItemsPerFolder,
                        [entries count] - MenuItemsPerFolder)];
    }
    return entries;
}

NSArray *MenuItemsFolderScan(NSString *folder, NSUInteger maxDepth)
{
    return Scan(folder, maxDepth, [NSFileManager defaultManager]);
}

static void AddStamp(NSMutableDictionary *stamps, NSString *path,
                     NSFileManager *fm)
{
    NSDate *date = [[fm attributesOfItemAtPath:
                     [path stringByResolvingSymlinksInPath] error:NULL]
                    fileModificationDate];
    stamps[path] = date ?: [NSNull null];
}

static void AddStamps(NSMutableDictionary *stamps, NSArray *entries,
                      NSFileManager *fm)
{
    for (NSDictionary *entry in entries) {
        NSArray *children = entry[MenuItemsChildrenKey];
        if (children != nil) {
            AddStamp(stamps, entry[MenuItemsPathKey], fm);
            AddStamps(stamps, children, fm);
        }
    }
}

NSDictionary *MenuItemsFolderStamps(NSString *folder, NSArray *entries)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary *stamps = [NSMutableDictionary dictionary];
    AddStamp(stamps, folder, fm);
    AddStamps(stamps, entries, fm);
    return stamps;
}

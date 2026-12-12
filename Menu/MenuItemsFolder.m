/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuItemsFolder.h"

NSString *const MenuItemsTitleKey = @"title";
NSString *const MenuItemsPathKey = @"path";
NSString *const MenuItemsChildrenKey = @"children";
NSString *const MenuItemsFolderKey = @"folder";

/* A menu of hundreds of items is no shortcut any more, and a folder of
   thousands (a link to /usr/bin) must not stall the menu bar. */
static const NSUInteger MenuItemsPerFolder = 100;

NSString *MenuItemsFolderPath(void)
{
    return [[NSHomeDirectory() stringByAppendingPathComponent:@"Library"]
            stringByAppendingPathComponent:@"Menu Items"];
}

BOOL MenuItemsFolderCreateIfPossible(NSString *folder)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDirectory = NO;
    if ([fm fileExistsAtPath:folder isDirectory:&isDirectory]) {
        return isDirectory;
    }
    NSString *library = [folder stringByDeletingLastPathComponent];
    if (![fm fileExistsAtPath:library isDirectory:&isDirectory]
        || !isDirectory || ![fm isWritableFileAtPath:library]) {
        return NO;
    }
    return [fm createDirectoryAtPath:folder withIntermediateDirectories:NO
                          attributes:nil error:NULL];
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
        if (isDirectory && !IsBundle(name)) {
            entry[MenuItemsFolderKey] = @YES;
            if (depthLeft > 0) {
                entry[MenuItemsChildrenKey] =
                    Scan(path, depthLeft - 1, fm) ?: @[];
            }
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

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "MBSystemMenu.h"
#import "MBMenuNode.h"
#import "MBSystemCommands.h"

NSString *const MBSystemMenuTitle = @"\u2318";

/* A symlink loop below an applications folder must not recurse until the
   stack is gone. */
static const NSUInteger MBScanDepth = 8;

static NSString *L(NSString *key)
{
    return NSLocalizedString(key, nil);
}

static void ScanFolder(NSString *dir, NSArray *relative, NSInteger priority,
                       NSMutableDictionary *apps, NSUInteger depth)
{
    if (depth > MBScanDepth) {
        return;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *entry in [fm contentsOfDirectoryAtPath:dir error:NULL]) {
        NSString *path = [dir stringByAppendingPathComponent:entry];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:path isDirectory:&isDir]) {
            continue;
        }
        if ([[entry pathExtension] isEqualToString:@"app"]) {
            NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
                                     [path stringByAppendingPathComponent:@"Contents/Info.plist"]];
            NSString *identifier = info[@"CFBundleIdentifier"];
            NSString *name = [entry stringByDeletingPathExtension];
            NSString *key = [identifier length] > 0 ? identifier : [name lowercaseString];
            NSDictionary *existing = apps[key];
            if (existing == nil || priority > [existing[@"priority"] integerValue]) {
                apps[key] = @{@"path": path, @"title": name, @"priority": @(priority),
                              @"relative": relative};
            }
        } else if (isDir && ![entry hasPrefix:@"."]) {
            ScanFolder(path, [relative arrayByAddingObject:entry], priority, apps, depth + 1);
        }
    }
}

static NSComparisonResult ByTitle(MBMenuNode *a, MBMenuNode *b)
{
    return [[a.title lowercaseString] compare:[b.title lowercaseString]];
}

/* tree: folder name -> subtree, "_apps" -> entries, "_path" -> folder. */
static NSArray *ItemsOfTree(NSDictionary *tree)
{
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *key in tree) {
        if ([key hasPrefix:@"_"]) {
            continue;
        }
        NSDictionary *subtree = tree[key];
        NSArray *children = ItemsOfTree(subtree);
        if ([children count] > 0) {
            [items addObject:[MBMenuNode submenuWithTitle:key role:MBMenuRoleSubmenu
                                                 children:children
                                                    token:@{@"open": subtree[@"_path"]}]];
        }
    }
    for (NSDictionary *app in tree[@"_apps"]) {
        [items addObject:[MBMenuNode itemWithTitle:app[@"title"]
                                             token:@{@"open": app[@"path"]}]];
    }
    [items sortUsingComparator:^NSComparisonResult(id a, id b) {
        return ByTitle(a, b);
    }];
    return items;
}

NSArray *MBSystemMenuApplicationItems(NSArray *roots)
{
    NSMutableDictionary *apps = [NSMutableDictionary dictionary];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSInteger priority = 0;
    for (NSString *root in roots) {
        priority++;
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:root isDirectory:&isDir] && isDir) {
            ScanFolder(root, @[], priority, apps, 0);
        }
    }
    NSMutableDictionary *tree = [NSMutableDictionary dictionary];
    for (NSDictionary *app in [apps allValues]) {
        NSArray *relative = app[@"relative"];
        NSString *dir = [app[@"path"] stringByDeletingLastPathComponent];
        for (NSUInteger i = 0; i < [relative count]; i++) {
            dir = [dir stringByDeletingLastPathComponent];
        }
        NSMutableDictionary *node = tree;
        for (NSString *component in relative) {
            dir = [dir stringByAppendingPathComponent:component];
            NSMutableDictionary *child = node[component];
            if (child == nil) {
                child = [NSMutableDictionary dictionaryWithObject:dir forKey:@"_path"];
                node[component] = child;
            }
            node = child;
        }
        NSMutableArray *list = node[@"_apps"];
        if (list == nil) {
            list = [NSMutableArray array];
            node[@"_apps"] = list;
        }
        [list addObject:app];
    }
    return ItemsOfTree(tree);
}

NSArray *MBSystemMenuPreferencePaneItems(NSArray *libraryFolders)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary *panes = [NSMutableDictionary dictionary];
    NSMutableArray *labels = [NSMutableArray array];
    for (NSString *library in libraryFolders) {
        NSString *dir = [library stringByAppendingPathComponent:@"Bundles"];
        for (NSString *entry in [fm contentsOfDirectoryAtPath:dir error:NULL]) {
            if (![[entry pathExtension] isEqualToString:@"prefPane"]) {
                continue;
            }
            NSString *path = [dir stringByAppendingPathComponent:entry];
            NSString *infoPath = [path stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"];
            if (![fm fileExistsAtPath:infoPath]) {
                infoPath = [path stringByAppendingPathComponent:@"Contents/Info.plist"];
            }
            NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:infoPath];
            if (info == nil) {
                continue;
            }
            NSString *label = info[@"NSPrefPaneIconLabel"];
            if ([label length] == 0) {
                label = [entry stringByDeletingPathExtension];
            } else {
                /* In the user's language, as System Preferences shows it. */
                label = [[NSBundle bundleWithPath:path] localizedStringForKey:@"NSPrefPaneIconLabel"
                                                                        value:label
                                                                        table:@"InfoPlist"];
            }
            if (panes[label] != nil) {
                continue;
            }
            panes[label] = [entry stringByDeletingPathExtension];
            [labels addObject:label];
        }
    }
    [labels sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *label in labels) {
        [items addObject:[MBMenuNode itemWithTitle:label token:@{@"pane": panes[label]}]];
    }
    return items;
}

static MBMenuNode *Command(NSString *title, NSString *command, NSString *key,
                           NSUInteger modifiers)
{
    return [MBMenuNode itemWithTitle:L(title) role:MBMenuRoleItem keyEquivalent:key
                           modifiers:modifiers enabled:YES token:@{@"command": command}];
}

/* An empty submenu would be disabled; the old Menu says so in it. */
static NSArray *OrNone(NSArray *items, NSString *none)
{
    if ([items count] > 0) {
        return items;
    }
    return @[ [MBMenuNode itemWithTitle:L(none) role:MBMenuRoleItem keyEquivalent:nil
                              modifiers:0 enabled:NO token:nil] ];
}

static NSArray *ApplicationRoots(void)
{
    /* Least important first. */
    return @[ @"/System/Application", @"/System/Applications", @"/Network/Application",
              @"/Network/Applications", @"/Applications", @"/Local/Application",
              @"/Local/Applications",
              [NSHomeDirectory() stringByAppendingPathComponent:@"Applications"] ];
}

static NSString *RootsSignature(NSArray *roots)
{
    NSMutableString *signature = [NSMutableString string];
    for (NSString *root in roots) {
        NSDate *date = [[[NSFileManager defaultManager] attributesOfItemAtPath:root error:NULL]
                           fileModificationDate];
        [signature appendFormat:@"%@|%f\n", root, [date timeIntervalSinceReferenceDate]];
    }
    return signature;
}

MBMenuNode *MBSystemMenuCurrent(void)
{
    static MBMenuNode *menu = nil;
    static NSString *signature = nil;
    NSArray *roots = ApplicationRoots();
    NSString *now = RootsSignature(roots);
    if (menu != nil && [now isEqualToString:signature]) {
        return menu;
    }
    NSArray *libraries = @[
        [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) lastObject] ?: @"",
        [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSLocalDomainMask, YES) lastObject] ?: @"",
        [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSSystemDomainMask, YES) lastObject] ?: @""
    ];
    NSArray *apps = OrNone(MBSystemMenuApplicationItems(roots), @"No applications found");
    NSArray *panes = OrNone(MBSystemMenuPreferencePaneItems(libraries),
                            @"No preference panes found");
    NSArray *items = @[
        Command(@"Search...", @"search", @" ", NSCommandKeyMask),
        [MBMenuNode separator],
        Command(@"About This Computer", @"about", nil, 0),
        [MBMenuNode separator],
        [MBMenuNode submenuWithTitle:L(@"Applications") role:MBMenuRoleSubmenu children:apps
                               token:nil],
        [MBMenuNode submenuWithTitle:L(@"System Preferences") role:MBMenuRoleSubmenu
                            children:panes token:@{@"command": @"preferences"}],
        [MBMenuNode separator],
        Command(@"Force Quit...", @"forceQuit", @"\033", NSCommandKeyMask | NSShiftKeyMask),
        [MBMenuNode separator]
    ];
    /* Sleep only where it works (Q406). */
    if ([[MBSystemCommands shared] canSleep]) {
        items = [items arrayByAddingObject:Command(@"Sleep", @"sleep", nil, 0)];
    }
    items = [items arrayByAddingObjectsFromArray:@[
        Command(@"Restart...", @"restart", nil, 0),
        Command(@"Shut Down...", @"shutDown", nil, 0),
        Command(@"Log Out...", @"logOut", nil, 0)
    ]];
    menu = [MBMenuNode submenuWithTitle:MBSystemMenuTitle role:MBMenuRoleSystemMenu
                               children:items token:nil];
    signature = now;
    return menu;
}

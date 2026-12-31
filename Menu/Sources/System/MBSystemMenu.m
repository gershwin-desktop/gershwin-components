/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "MBSystemMenu.h"
#import "MBMenuNode.h"
#import "MBSystemCommands.h"
#import "MenuItemsFolder.h"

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
        /* The application's own icon, read when the submenu opens (Q073). */
        [items addObject:[[MBMenuNode itemWithTitle:app[@"title"]
                                              token:@{@"open": app[@"path"]}]
                             nodeWithIconPath:nil iconFile:app[@"path"]]];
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
            /* The icon file lies in the pane's Resources, or Contents/Resources
               in the standard layout. */
            NSString *iconFile = nil;
            NSString *iconName = info[@"NSPrefPaneIconFile"];
            if ([iconName length] > 0) {
                NSString *resources = [path stringByAppendingPathComponent:@"Resources"];
                if (![fm fileExistsAtPath:resources]) {
                    resources = [path stringByAppendingPathComponent:@"Contents/Resources"];
                }
                NSString *candidate = [resources stringByAppendingPathComponent:iconName];
                iconFile = [fm fileExistsAtPath:candidate] ? candidate : nil;
            }
            panes[label] = @{@"name": [entry stringByDeletingPathExtension],
                             @"icon": iconFile ?: @""};
            [labels addObject:label];
        }
    }
    [labels sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *label in labels) {
        NSDictionary *pane = panes[label];
        [items addObject:[[MBMenuNode itemWithTitle:label token:@{@"pane": pane[@"name"]}]
                             nodeWithIconPath:[pane[@"icon"] length] > 0 ? pane[@"icon"] : nil
                                     iconFile:nil]];
    }
    return items;
}

static MBMenuNode *Command(NSString *title, NSString *command, NSString *key,
                           NSUInteger modifiers)
{
    return [MBMenuNode itemWithTitle:L(title) role:MBMenuRoleItem keyEquivalent:key
                           modifiers:modifiers enabled:YES token:@{@"command": command}];
}

/* A line that says why a submenu is empty or still being read: an empty
   submenu would be disabled, and it cannot be chosen. */
static MBMenuNode *Note(NSString *text)
{
    return [MBMenuNode itemWithTitle:L(text) role:MBMenuRoleItem keyEquivalent:nil
                           modifiers:0 enabled:NO token:nil];
}

static NSArray *OrNone(NSArray *items, NSString *none)
{
    return [items count] > 0 ? items : @[ Note(none) ];
}

/* What the Menu Items folder holds, as items; a folder is a submenu that
   is read when it opens (Q444), so only a placeholder is in it now. */
static NSArray *NodesOfEntries(NSArray *entries)
{
    NSMutableArray *nodes = [NSMutableArray array];
    for (NSDictionary *entry in entries) {
        NSString *path = entry[MenuItemsPathKey];
        MBMenuNode *node;
        if ([entry[MenuItemsFolderKey] boolValue]) {
            node = [MBMenuNode submenuWithTitle:entry[MenuItemsTitleKey]
                                           role:MBMenuRoleSubmenu
                                       children:@[ Note(NSLocalizedString(@"Reading...", @"Menu item while a menu is read")) ]
                                          token:@{@"open": path, @"folder": path}];
        } else {
            node = [MBMenuNode itemWithTitle:entry[MenuItemsTitleKey] token:@{@"open": path}];
        }
        [nodes addObject:[node nodeWithIconPath:nil iconFile:path]];
    }
    return nodes;
}

BOOL MBSystemMenuIsPlainFolder(NSString *path)
{
    /* Asked on the main thread only. */
    static NSSet *bundles;
    if (bundles == nil) {
        bundles = [NSSet setWithObjects:@"app", @"bundle", @"prefPane", @"service",
                                        @"framework", @"plugin", @"rtfd", nil];
    }
    BOOL isDir = NO;
    if ([path length] == 0
        || ![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir]) {
        return NO;
    }
    return isDir && ![bundles containsObject:[path pathExtension]];
}

NSArray *MBSystemMenuFolderItems(NSString *folder)
{
    return OrNone(NodesOfEntries(MenuItemsFolderScan(folder, 0)), NSLocalizedString(@"No Items", @"Menu item when a folder of the menu has no items"));
}

static NSArray *ApplicationRoots(void)
{
    /* Least important first. */
    return @[ @"/System/Application", @"/System/Applications", @"/Network/Application",
              @"/Network/Applications", @"/Applications", @"/Local/Application",
              @"/Local/Applications",
              [NSHomeDirectory() stringByAppendingPathComponent:@"Applications"] ];
}

/* The folders' dates (a folder's date changes when an entry comes or goes;
   only that is looked at, Q444). */
static NSString *Signature(NSArray *folders)
{
    NSMutableString *signature = [NSMutableString string];
    for (NSString *folder in folders) {
        NSDate *date = [[[NSFileManager defaultManager]
                            attributesOfItemAtPath:[folder stringByResolvingSymlinksInPath]
                                             error:NULL] fileModificationDate];
        [signature appendFormat:@"%@|%f\n", folder, [date timeIntervalSinceReferenceDate]];
    }
    return signature;
}

MBMenuNode *MBSystemMenuCurrent(void)
{
    return MBSystemMenuCurrentWithFolder(MenuItemsFolderPath());
}

MBMenuNode *MBSystemMenuCurrentWithFolder(NSString *folder)
{
    /* The applications and panes, and the Menu Items folder, are read
       again each when its own folders changed. */
    static NSArray *apps = nil, *panes = nil, *folderItems = nil;
    static NSString *appsSignature = nil, *folderSignature = nil;
    static MBMenuNode *menu = nil;
    NSArray *roots = ApplicationRoots();
    NSString *appsNow = Signature(roots);
    if (![appsNow isEqualToString:appsSignature]) {
        NSArray *libraries = @[
            [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) lastObject] ?: @"",
            [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSLocalDomainMask, YES) lastObject] ?: @"",
            [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSSystemDomainMask, YES) lastObject] ?: @""
        ];
        apps = OrNone(MBSystemMenuApplicationItems(roots), NSLocalizedString(@"No applications found", @"Menu item when no program was found"));
        panes = OrNone(MBSystemMenuPreferencePaneItems(libraries), NSLocalizedString(@"No preference panes found", @"Menu item when no preference pane was found"));
        appsSignature = appsNow;
        menu = nil;
    }
    if (folderSignature == nil) {
        /* Made once, when Menu starts, so the user finds where to put
           things; never Library itself (Q446). */
        MenuItemsFolderCreateIfPossible(folder);
    }
    NSString *folderNow = Signature(@[ folder ]);
    if (![folderNow isEqualToString:folderSignature]) {
        folderItems = NodesOfEntries(MenuItemsFolderScan(folder, 0));
        folderSignature = folderNow;
        menu = nil;
    }
    if (menu != nil) {
        return menu;
    }
    NSMutableArray *items = [NSMutableArray arrayWithArray:@[
        Command(NSLocalizedString(@"Search...", @"System menu item that opens the menu search"), @"search", @" ", NSCommandKeyMask),
        [MBMenuNode separator],
        Command(NSLocalizedString(@"About This Computer", @"System menu item and window title"), @"about", nil, 0),
        [MBMenuNode separator],
        [MBMenuNode submenuWithTitle:L(@"Applications") role:MBMenuRoleSubmenu children:apps
                               token:nil],
        [MBMenuNode submenuWithTitle:L(@"System Preferences") role:MBMenuRoleSubmenu
                            children:panes token:@{@"command": @"preferences"}],
        [MBMenuNode separator]
    ]];
    /* A section of its own above Force Quit, left out when empty. */
    if ([folderItems count] > 0) {
        [items addObjectsFromArray:folderItems];
        [items addObject:[MBMenuNode separator]];
    }
    [items addObjectsFromArray:@[
        Command(NSLocalizedString(@"Force Quit...", @"System menu item that opens the Force Quit panel"), @"forceQuit", @"\033", NSCommandKeyMask | NSShiftKeyMask),
        [MBMenuNode separator]
    ]];
    /* Sleep only where it works (Q406). */
    if ([[MBSystemCommands shared] canSleep]) {
        [items addObject:Command(NSLocalizedString(@"Sleep", @"System menu item that puts the computer to sleep"), @"sleep", nil, 0)];
    }
    [items addObjectsFromArray:@[
        Command(NSLocalizedString(@"Restart...", @"System menu item that restarts the computer"), @"restart", nil, 0),
        Command(NSLocalizedString(@"Shut Down...", @"System menu item that shuts the computer down"), @"shutDown", nil, 0),
        Command(NSLocalizedString(@"Log Out...", @"System menu item that logs the user out"), @"logOut", nil, 0)
    ]];
    menu = [MBMenuNode submenuWithTitle:MBSystemMenuTitle role:MBMenuRoleSystemMenu
                               children:items token:nil];
    return menu;
}

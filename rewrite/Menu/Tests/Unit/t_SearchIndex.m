/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the search finds (S7): the menu items it reads from the model,
   their ranking and cap, programs and paths when the menus hold little,
   the files of the metadata index, the rows and separators of the list,
   the keys that move through it, and the programs read from the folders.
   Pure, so no display; the folders are made in a scratch directory. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBMenuNode.h"
#import "MBSearchIndex.h"

static MBMenuNode *Leaf(NSString *title, BOOL enabled)
{
    return [MBMenuNode itemWithTitle:title role:MBMenuRoleItem keyEquivalent:nil modifiers:0
                             enabled:enabled token:@{@"native": title}];
}

static MBMenuNode *Menu(NSString *title, NSArray *children)
{
    return [MBMenuNode submenuWithTitle:title role:MBMenuRoleSubmenu children:children
                                  token:nil];
}

static NSArray *Titles(NSArray *results)
{
    NSMutableArray *titles = [NSMutableArray array];
    for (id result in results) {
        [titles addObject:[result isKindOfClass:[MBSearchResult class]]
                              ? [(MBSearchResult *)result title] : @"-"];
    }
    return titles;
}

static NSArray *NoFolder(NSString *folder)
{
    return @[];
}

static NSArray *Bar(void)
{
    MBMenuNode *system = [MBMenuNode submenuWithTitle:@"\u2318" role:MBMenuRoleSystemMenu
        children:@[ [MBMenuNode itemWithTitle:@"Search..." token:@{@"command": @"search"}],
                    [MBMenuNode separator],
                    Menu(@"Applications", @[ [MBMenuNode itemWithTitle:@"MPlayer"
                                                                  token:@{@"open": @"/A/MPlayer.app"}] ]),
                    [MBMenuNode itemWithTitle:@"No windows" token:nil] ]
        token:nil];
    MBMenuNode *file = Menu(@"File", @[ Leaf(@"Open...", YES), Leaf(@"Open Recent Player", YES),
                                        [MBMenuNode separator], Leaf(@"Print", NO),
                                        Menu(@"Export", @[ Leaf(@"As Text", YES) ]) ]);
    MBMenuNode *view = Menu(@"View", @[ Leaf(@"Player", YES), Leaf(@"Show Playlist", YES) ]);
    return @[ system, file, view ];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSArray *(^none)(NSString *) = ^NSArray *(NSString *folder) { return NoFolder(folder); };
    BOOL (^noDir)(NSString *) = ^BOOL(NSString *path) { return NO; };

    START_SET("the menu items")
        NSArray *entries = MBSearchMenuEntries(Bar());
        PASS_EQUAL(Titles(entries),
                   (@[ @"\u2318 \u25B7 Applications \u25B7 MPlayer", @"File \u25B7 Open...",
                       @"File \u25B7 Open Recent Player", @"File \u25B7 Print",
                       @"File \u25B7 Export \u25B7 As Text", @"View \u25B7 Player",
                       @"View \u25B7 Show Playlist" ]),
                   "every leaf with a token by its path, in menu order; separators, submenus, "
                   "items without a token and Menu's own Search item left out (Q322)");
        MBSearchResult *print = entries[3];
        PASS(!print.enabled, "a disabled item stays disabled");
        PASS_EQUAL(print.topMenu, @"File", "the top-level menu is kept for the separators");
        PASS([entries[0] bringsProgramForward] && ![entries[1] bringsProgramForward],
             "an application brings a program forward, a menu action does not (Q306)");
        PASS([print.node.title isEqualToString:@"Print"], "a result chooses the item's own node");
        PASS([MBSearchMenuEntries(nil) count] == 0, "no menus, no items (the bar cleared, Q302)");
    END_SET("the menu items")

    START_SET("ranking (Q324)")
        NSArray *entries = MBSearchMenuEntries(Bar());
        PASS_EQUAL(Titles(MBSearchResults(entries, @"play", nil, none, noDir)),
                   (@[ @"View \u25B7 Player", @"File \u25B7 Open Recent Player",
                       @"View \u25B7 Show Playlist",
                       @"\u2318 \u25B7 Applications \u25B7 MPlayer" ]),
                   "title prefix, then a word start, then the title contains it");
        PASS_EQUAL(Titles(MBSearchResults(entries, @"EXPORT", nil, none, noDir)),
                   (@[ @"File \u25B7 Export \u25B7 As Text" ]),
                   "then the path contains it, without case");
        PASS_EQUAL(Titles(MBSearchResults(entries, @"open", nil, none, noDir)),
                   (@[ @"File \u25B7 Open...", @"File \u25B7 Open Recent Player" ]),
                   "menu order within a rank");
        PASS([MBSearchResults(entries, @"", nil, none, noDir) count] == 0, "nothing for nothing");
        NSMutableArray *many = [NSMutableArray array];
        for (int i = 0; i < 20; i++) {
            [many addObject:Leaf([NSString stringWithFormat:@"Zoom %02d", i], YES)];
        }
        [many addObject:Leaf(@"Item zoom", YES)];
        [many insertObject:Leaf(@"zoomed", YES) atIndex:20];
        NSArray *capped = MBSearchResults(MBSearchMenuEntries(@[ Menu(@"View", many) ]), @"zoom",
                                          nil, none, noDir);
        PASS([capped count] == MBSearchMaxResults && MBSearchMaxResults == 15, "at most 15");
        PASS([[capped lastObject] node].title != nil
             && [[[capped lastObject] node].title isEqualToString:@"Zoom 14"],
             "the cap after ranking: prefixes in menu order fill it");
    END_SET("ranking (Q324)")

    START_SET("programs and paths when the menus hold little (Q325, Q326)")
        MBSearchPrograms *programs = [[[MBSearchPrograms alloc] init] autorelease];
        programs.applications = @[ @{@"name": @"Terminal", @"path": @"/A/Terminal.app"},
                                   @{@"name": @"TextEdit", @"path": @"/A/TextEdit.app"} ];
        programs.entries = @[ @{@"name": @"Terminal", @"argv": @[ @"xterm" ]},
                              @{@"name": @"Tetris Game", @"argv": @[ @"/usr/games/tetris", @"-x" ]} ];
        programs.commands = @[ @{@"name": @"tee", @"path": @"/usr/bin/tee"},
                               @{@"name": @"tetris", @"path": @"/usr/games/tetris"},
                               @{@"name": @"xterm", @"path": @"/usr/bin/xterm"} ];
        NSArray *results = MBSearchResults(@[], @"te", programs, none, noDir);
        PASS_EQUAL(Titles(results), (@[ @"Terminal", @"TextEdit", @"Tetris Game", @"/usr/bin/tee" ]),
                   "applications, then desktop entries (an application's name wins), then "
                   "commands (one a desktop entry runs left out)");
        MBSearchResult *app = results[0];
        PASS_EQUAL(app.node.token, (@{@"open": @"/A/Terminal.app"}), "an application is opened");
        PASS_EQUAL([results[2] node].token, (@{@"run": @[ @"/usr/games/tetris", @"-x" ]}),
                   "a desktop entry runs its command line");
        PASS_EQUAL([results[3] node].token, (@{@"run": @[ @"/usr/bin/tee" ]}),
                   "a command runs");
        PASS([results[1] bringsProgramForward] && [results[3] bringsProgramForward],
             "every program brings itself forward (Q306)");
        PASS_EQUAL([results[2] group], @"entry", "each kind is a group");
        NSArray *withMenus = MBSearchResults(MBSearchMenuEntries(Bar()), @"p", programs, none, noDir);
        PASS([[withMenus lastObject] node].token[@"run"] == nil,
             "three menu results or more bring no programs");
        PASS_EQUAL(Titles(MBSearchResults(@[], @"TEX", programs, none, noDir)), (@[ @"TextEdit" ]),
                   "names compared without case");

        NSArray *(^folders)(NSString *) = ^NSArray *(NSString *folder) {
            return [folder isEqualToString:@"/"] ? @[ @"bin", @"usr", @"Users", @"var" ]
                 : [folder isEqualToString:NSHomeDirectory()] ? @[ @"Documents", @"notes.txt" ] : @[];
        };
        BOOL (^isDir)(NSString *) = ^BOOL(NSString *path) { return ![path hasSuffix:@".txt"]; };
        NSArray *paths = MBSearchResults(@[], @"/us", programs, folders, isDir);
        PASS_EQUAL(Titles(paths), (@[ @"/usr", @"/Users" ]),
                   "a path offers its folder's entries that start with its last part");
        PASS_EQUAL([paths[0] node].token, (@{@"open": @"/usr"}), "a folder is opened");
        PASS(![paths[0] bringsProgramForward], "and gives the keyboard back");
        NSArray *home = MBSearchResults(@[], @"~/", programs, folders, isDir);
        PASS([home count] == 2 && [home[0] enabled] && ![home[1] enabled],
             "~/ lists the home folder; what is not a folder is shown disabled");
    END_SET("programs and paths when the menus hold little (Q325, Q326)")

    START_SET("desktop entry command lines")
        PASS_EQUAL(MBSearchExecArguments(@"gedit %U"), (@[ @"gedit" ]), "field codes left out");
        PASS_EQUAL(MBSearchExecArguments(@"\"/opt/My App/run\" --name \"a \\\"b\\\"\" 100%%"),
                   (@[ @"/opt/My App/run", @"--name", @"a \"b\"", @"100%" ]),
                   "quoted arguments, escapes in quotes and a doubled percent sign kept as one");
        PASS([MBSearchExecArguments(nil) count] == 0 && [MBSearchExecArguments(@"  ") count] == 0,
             "nothing to run");
    END_SET("desktop entry command lines")

    START_SET("the metadata index's files (Q325, Q327, Q328)")
        NSArray *menu = MBSearchResults(MBSearchMenuEntries(Bar()), @"Print", nil, none, noDir);
        PASS(MBSearchWantsFiles(menu, @"Print"), "fewer than 3 menu results ask for files");
        PASS(!MBSearchWantsFiles(menu, @"P"), "not for a single character");
        PASS(!MBSearchWantsFiles(MBSearchResults(MBSearchMenuEntries(Bar()), @"p", nil, none, noDir),
                                 @"pl"),
             "not when the menus gave enough");
        NSArray *files = MBSearchResultsWithFiles(menu, @[ @"/home/a/print.txt", @"/home/a/print.txt",
                                                           @"/home/a/Prints" ]);
        PASS_EQUAL(Titles(files), (@[ @"File \u25B7 Print", @"/home/a/print.txt", @"/home/a/Prints" ]),
                   "appended once each, after the rest");
        PASS_EQUAL([files[1] group], @"file", "in a group of their own");
        NSMutableArray *lots = [NSMutableArray array];
        for (int i = 0; i < 30; i++) {
            [lots addObject:[NSString stringWithFormat:@"/f%d", i]];
        }
        PASS([MBSearchResultsWithFiles(menu, lots) count] == MBSearchMaxResults, "within the cap");
    END_SET("the metadata index's files (Q325, Q327, Q328)")

    START_SET("rows and separators (Q329)")
        NSArray *bar = @[ Menu(@"View", @[ Leaf(@"Playback", YES), Leaf(@"Playlist", YES) ]),
                          Menu(@"File", @[ Leaf(@"Place", YES) ]) ];
        NSArray *results = MBSearchResultsWithFiles(
            MBSearchResults(MBSearchMenuEntries(bar), @"pla", nil, none, noDir), @[ @"/x/pla.txt" ]);
        PASS_EQUAL(Titles(MBSearchRows(results, 15)),
                   (@[ @"View \u25B7 Playback", @"View \u25B7 Playlist", @"-",
                       @"File \u25B7 Place", @"-", @"/x/pla.txt" ]),
                   "between top-level menus and between groups, never between two results of "
                   "one menu (the first two included)");
        PASS_EQUAL(Titles(MBSearchRows(results, 2)),
                   (@[ @"View \u25B7 Playback", @"View \u25B7 Playlist" ]),
                   "only as many results as fit");
        PASS_EQUAL(Titles(MBSearchRows(results, 3)),
                   (@[ @"View \u25B7 Playback", @"View \u25B7 Playlist", @"-",
                       @"File \u25B7 Place" ]),
                   "separators do not count as rows (they are drawn lower)");
        PASS([MBSearchRows(@[], 15) count] == 0, "no rows for no results");
    END_SET("rows and separators (Q329)")

    START_SET("Up and Down (Q313)")
        NSArray *entries = MBSearchMenuEntries(Bar());
        NSArray *rows = MBSearchRows(MBSearchResults(entries, @"p", nil, none, noDir), 15);
        /* Print (disabled) is in there. */
        PASS_EQUAL(Titles(rows), (@[ @"File \u25B7 Print", @"-", @"View \u25B7 Player", @"-",
                                     @"File \u25B7 Open Recent Player", @"-",
                                     @"View \u25B7 Show Playlist", @"-",
                                     @"\u2318 \u25B7 Applications \u25B7 MPlayer", @"-",
                                     @"File \u25B7 Open...", @"File \u25B7 Export \u25B7 As Text" ]),
                   "the rows");
        PASS(MBSearchStep(rows, -1, 1) == 2, "the first enabled row from the start");
        PASS(MBSearchStep(rows, 2, 1) == 4, "Down skips separators");
        PASS(MBSearchStep(rows, 11, 1) == 2, "and comes around past a disabled row");
        PASS(MBSearchStep(rows, 2, -1) == 11, "Up comes around the other way");
        PASS(MBSearchStep(rows, -1, -1) == 11, "the last enabled row from the end");
        PASS(MBSearchStep(@[], -1, 1) == -1, "none without rows");
        PASS(MBSearchStep(MBSearchRows(MBSearchResults(entries, @"print", nil, none, noDir), 15),
                          -1, 1) == -1,
             "none when no row is enabled");
    END_SET("Up and Down (Q313)")

    START_SET("the programs on the disk")
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"t_SearchIndex.%d", getpid()]];
        NSString *apps = [root stringByAppendingPathComponent:@"Applications"];
        NSString *entriesA = [root stringByAppendingPathComponent:@"user"];
        NSString *entriesB = [root stringByAppendingPathComponent:@"system"];
        NSString *bin1 = [root stringByAppendingPathComponent:@"bin1"];
        NSString *bin2 = [root stringByAppendingPathComponent:@"bin2"];
        for (NSString *dir in @[ [apps stringByAppendingPathComponent:@"Zed.app"],
                                 [apps stringByAppendingPathComponent:@"alpha.app"],
                                 [apps stringByAppendingPathComponent:@"Folder"],
                                 entriesA, entriesB, [bin1 stringByAppendingPathComponent:@"dir"],
                                 bin2 ]) {
            [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        }
        NSString *entry = @"[Desktop Entry]\nType=Application\nName=%@\nExec=%@\n%@";
        [[NSString stringWithFormat:entry, @"Mine", @"mine %f", @""]
            writeToFile:[entriesA stringByAppendingPathComponent:@"a.desktop"] atomically:NO
               encoding:NSUTF8StringEncoding error:NULL];
        [[NSString stringWithFormat:entry, @"System A", @"sys", @""]
            writeToFile:[entriesB stringByAppendingPathComponent:@"a.desktop"] atomically:NO
               encoding:NSUTF8StringEncoding error:NULL];
        [[NSString stringWithFormat:entry, @"Hidden", @"h", @"NoDisplay=true\n"]
            writeToFile:[entriesB stringByAppendingPathComponent:@"b.desktop"] atomically:NO
               encoding:NSUTF8StringEncoding error:NULL];
        [[NSString stringWithFormat:entry, @"Gone", @"g", @"Hidden=true\n"]
            writeToFile:[entriesB stringByAppendingPathComponent:@"c.desktop"] atomically:NO
               encoding:NSUTF8StringEncoding error:NULL];
        for (NSString *file in @[ [bin1 stringByAppendingPathComponent:@"tool"],
                                  [bin2 stringByAppendingPathComponent:@"tool"],
                                  [bin2 stringByAppendingPathComponent:@"other"],
                                  [bin2 stringByAppendingPathComponent:@"data"] ]) {
            [@"#!/bin/sh\n" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
            if (![file hasSuffix:@"data"]) {
                [fm setAttributes:@{NSFilePosixPermissions: @0755} ofItemAtPath:file error:NULL];
            }
        }
        MBSearchPrograms *found = MBSearchProgramsScan(@[ apps, @"/nonexistent" ],
                                                       @[ entriesA, entriesB ],
                                                       [NSString stringWithFormat:@"%@::%@", bin1, bin2]);
        PASS_EQUAL([found.applications valueForKey:@"name"], (@[ @"alpha", @"Zed" ]),
                   "the bundles at the folder's top, by name without case");
        PASS_EQUAL([found.applications[1] objectForKey:@"path"],
                   [apps stringByAppendingPathComponent:@"Zed.app"], "with their paths");
        PASS_EQUAL(found.entries, (@[ @{@"name": @"Mine", @"argv": @[ @"mine" ]} ]),
                   "the user's entry wins over the system's of the same file; hidden ones and "
                   "those not for menus left out");
        PASS_EQUAL([found.commands valueForKey:@"path"],
                   (@[ [bin1 stringByAppendingPathComponent:@"tool"],
                       [bin2 stringByAppendingPathComponent:@"other"] ]),
                   "executable files of PATH, a name once (the first folder wins), folders and "
                   "other files left out");
        [fm removeItemAtPath:root error:NULL];
    END_SET("the programs on the disk")

    [pool release];
    return 0;
}

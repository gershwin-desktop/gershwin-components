/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* normalizeMenu for a program's first menu (gathering the application
   menu, Quit kept in File, the Info submenu flattened, menus left alone,
   Q121), on model values; that the value a source gave is never changed
   (Q286); the whole rule on the menus gs-client sends; and the Quit rules
   for a window's record (Q266, Q285).  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBMenuNode.h"
#import "MBNormalizeMenu.h"
#import <AppKit/NSEvent.h>

static MBMenuNode *Item(NSString *title)
{
    return [MBMenuNode itemWithTitle:title token:[NSString stringWithFormat:@"path of %@", title]];
}

static MBMenuNode *Key(NSString *title, NSString *key, NSUInteger modifiers)
{
    return [MBMenuNode itemWithTitle:title role:MBMenuRoleItem keyEquivalent:key
                           modifiers:modifiers enabled:YES token:title];
}

static MBMenuNode *Sep(void)
{
    return [MBMenuNode separator];
}

static MBMenuNode *Submenu(NSString *title, NSArray *items)
{
    return [MBMenuNode submenuWithTitle:title role:MBMenuRoleSubmenu children:items token:nil];
}

static MBMenuNode *Bar(NSString *title, NSArray *menus)
{
    return [MBMenuNode submenuWithTitle:title role:MBMenuRoleSubmenu children:menus token:nil];
}

/* "-" for a separator, ">" before the title of an item with a submenu. */
static NSString *Layout(MBMenuNode *menu)
{
    NSMutableArray *parts = [NSMutableArray array];
    for (MBMenuNode *item in menu.children) {
        if ([item isSeparator]) {
            [parts addObject:@"-"];
        } else {
            [parts addObject:[NSString stringWithFormat:@"%@%@",
                                       item.children != nil ? @">" : @"", item.title]];
        }
    }
    return [parts componentsJoinedByString:@"|"];
}

static MBMenuNode *At(MBMenuNode *menu, NSUInteger i)
{
    return [menu.children objectAtIndex:i];
}

/* As MBNormalizeProgramMenu applies it: to the first menu, named by its title. */
static MBMenuNode *Inline(MBMenuNode *bar)
{
    if ([bar.children count] == 0 || At(bar, 0).children == nil) {
        return bar;
    }
    MBMenuNode *app = MBInlineInfoSubmenu(At(bar, 0), At(bar, 0).title);
    NSMutableArray *menus = [[bar.children mutableCopy] autorelease];
    [menus replaceObjectAtIndex:0 withObject:app];
    return [bar nodeWithChildren:menus];
}

static MBMenuNode *TerminalBar(void)
{
    return Bar(@"Terminal", @[ Submenu(@"Terminal", @[
                                   Submenu(@"Info", @[ Item(@"Info Panel..."), Item(@"Preferences..."),
                                                       Item(@"Terminal Services..."),
                                                       Item(@"Benchmark") ]),
                                   Submenu(@"Services", @[ Item(@"Open in Terminal") ]),
                                   Item(@"Hide"), Item(@"Quit") ]),
                               Submenu(@"Shell", @[ Item(@"New") ]) ]);
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("the label of the info panel item")
        PASS(MBLabelOpensInfoPanel(@"Info Panel..."), "Info Panel... opens the info panel");
        PASS(MBLabelOpensInfoPanel(@"Info..."), "Info... does");
        PASS(MBLabelOpensInfoPanel(@"info panel\u2026"), "so does it with an ellipsis, in any case");
        PASS(MBLabelOpensInfoPanel(@"About..."), "About... does");
        PASS(!MBLabelOpensInfoPanel(@"Preferences..."), "Preferences... does not");
        PASS(!MBLabelOpensInfoPanel(@"Information Center"), "nor a longer label");
        PASS(!MBLabelOpensInfoPanel(nil), "nor no label");
    END_SET("the label of the info panel item")

    START_SET("Quit by label and key")
        PASS(MBNodeIsQuit(Item(@"Quit gs-client")), "Quit <Name> quits");
        PASS(MBNodeIsQuit(Key(@"Leave", @"q", NSCommandKeyMask)), "Command-Q quits");
        PASS(MBNodeIsQuit(Key(@"Leave", @"q", NSControlKeyMask)), "Control-Q quits");
        PASS(!MBNodeIsQuit(Key(@"Leave", @"q", NSCommandKeyMask | NSShiftKeyMask)),
             "Command-Shift-Q does not");
        PASS(!MBNodeIsQuit(Key(@"Leave", @"Q", NSCommandKeyMask)), "nor a capital Q");
        PASS(!MBNodeIsQuit(Item(@"Exit Full Screen")), "Exit Full Screen does not");
        PASS(!MBNodeIsQuit(Submenu(@"Quit", @[])), "a submenu never quits");
    END_SET("Quit by label and key")

    START_SET("Terminal's application menu")
        MBMenuNode *bar = TerminalBar();
        MBMenuNode *infoPanel = At(At(At(bar, 0), 0), 0);
        MBMenuNode *inlined = Inline(bar);
        PASS(inlined != bar, "the menu changes");
        MBMenuNode *app = At(inlined, 0);
        PASS_EQUAL(Layout(app),
                   @"About Terminal|-|Preferences...|Terminal Services...|Benchmark|-|>Services|Hide|Quit",
                   "the Info items stand in the application menu, About first");
        PASS_EQUAL(At(app, 0).token, infoPanel.token,
                   "About Terminal is the program's Info Panel item, still naming its place");
        PASS_EQUAL(Layout(At(inlined, 1)), @"New", "other menus stay as they are");
        PASS(Inline(inlined) == inlined, "a second pass changes nothing");
        PASS_EQUAL(Layout(At(bar, 0)), @">Info|>Services|Hide|Quit",
                   "the value the source gave is unchanged (Q286)");
    END_SET("Terminal's application menu")

    START_SET("separators")
        MBMenuNode *bar = Bar(@"Ink", @[ Submenu(@"Ink", @[
                                  Item(@"Open Recent"), Sep(),
                                  Submenu(@"Info", @[ Sep(), Item(@"Info..."), Sep(), Sep(),
                                                      Item(@"Help"), Sep() ]),
                                  Sep(), Item(@"Quit") ]) ]);
        PASS_EQUAL(Layout(At(Inline(bar), 0)), @"Open Recent|-|About Ink|-|Help|-|Quit",
                   "never two separators in a row, none added beside one there");

        bar = Bar(@"Ink", @[ Submenu(@"Ink", @[ Item(@"Open"),
                                                Submenu(@"Info", @[ Item(@"Preferences..."),
                                                                    Item(@"Info Panel...") ]),
                                                Item(@"Quit") ]) ]);
        PASS_EQUAL(Layout(At(Inline(bar), 0)), @"Open|-|Preferences...|About Ink|-|Quit",
                   "a separator on each side of the moved items; About renamed where it is");

        bar = Bar(@"Ink", @[ Submenu(@"Ink", @[ Submenu(@"Info", @[ Item(@"Info Panel..."),
                                                                    Item(@"Info Panel...") ]) ]) ]);
        PASS_EQUAL(Layout(At(Inline(bar), 0)), @"About Ink|-|Info Panel...",
                   "only one item is named About");

        bar = Bar(@"Ink", @[ Submenu(@"Ink", @[ Submenu(@"Info", @[]) ]),
                             Submenu(@"Edit", @[ Item(@"Copy") ]) ]);
        PASS(Inline(bar) != bar, "an empty Info submenu goes away");
        PASS_EQUAL(Layout(At(Inline(bar), 0)), @"", "and leaves nothing behind");

        MBMenuNode *app = Submenu(@"Ink", @[ Submenu(@"Info", @[ Item(@"Info Panel...") ]) ]);
        PASS_EQUAL(Layout(MBInlineInfoSubmenu(app, nil)), @"Info Panel...",
                   "without the program's name the item keeps its label");
    END_SET("separators")

    START_SET("menus left alone")
        MBMenuNode *bar = Bar(@"Ink", @[ Submenu(@"File", @[ Item(@"Open") ]),
                                         Submenu(@"Edit", @[ Submenu(@"Info", @[ Item(@"Info Panel...") ]) ]) ]);
        PASS(Inline(bar) == bar, "an Info submenu beyond the first menu stays");
        bar = Bar(@"Ink", @[ Submenu(@"Ink", @[ Item(@"Info"), Item(@"Quit") ]) ]);
        PASS(Inline(bar) == bar, "an Info item without a submenu stays");
        bar = Bar(@"Ink", @[ Item(@"Info") ]);
        PASS(Inline(bar) == bar, "a bar whose first item has no menu stays");
        PASS(MBInlineInfoSubmenu(nil, @"Ink") == nil, "no menu at all is fine");
    END_SET("menus left alone")

    START_SET("a bar laid out for a vertical menu")
        MBMenuNode *bar = Bar(@"gs-client", @[ Item(@"About"), Submenu(@"File", @[ Item(@"New") ]),
                                               Submenu(@"Edit", @[ Item(@"Copy") ]),
                                               Item(@"Quit gs-client") ]);
        MBMenuNode *gathered = MBGatherApplicationMenu(bar, @"gs-client");
        PASS_EQUAL(Layout(gathered), @">gs-client|>File|>Edit",
                   "an application menu named after the program stands first");
        PASS_EQUAL(Layout(At(gathered, 0)), @"About|Quit gs-client",
                   "holding the items that stood in the bar, in their order");
        PASS_EQUAL(At(At(gathered, 0), 1).token, @"path of Quit gs-client",
                   "they are the program's own items, still naming their place in its menu");
        PASS(MBGatherApplicationMenu(gathered, @"gs-client") == gathered,
             "a second pass changes nothing");

        bar = Bar(@"Ink", @[ Submenu(@"Info", @[ Item(@"Info Panel..."), Item(@"Preferences...") ]),
                             Submenu(@"File", @[ Item(@"Open") ]), Sep(),
                             Submenu(@"Services", @[ Item(@"Open in Ink") ]), Item(@"Hide"),
                             Item(@"Quit") ]);
        gathered = MBGatherApplicationMenu(bar, @"Ink");
        PASS_EQUAL(Layout(gathered), @">Ink|>File", "Info and Services go too");
        PASS_EQUAL(Layout(At(Inline(gathered), 0)),
                   @"About Ink|-|Preferences...|-|>Services|Hide|Quit",
                   "and the Info items then stand in the application menu as under any theme");

        bar = Bar(@"Ink", @[ Submenu(@"File", @[ Item(@"Open") ]),
                             Submenu(@"Ink", @[ Item(@"About Ink") ]), Item(@"Quit") ]);
        gathered = MBGatherApplicationMenu(bar, @"Ink");
        PASS_EQUAL(Layout(gathered), @">Ink|>File", "an application menu further on is used and moved to the front");
        PASS_EQUAL(Layout(At(gathered, 0)), @"About Ink|Quit", "with the gathered items after its own");
    END_SET("a bar laid out for a vertical menu")

    START_SET("bars that need no gathering")
        MBMenuNode *bar = TerminalBar();
        PASS(MBGatherApplicationMenu(bar, @"Terminal") == bar,
             "a bar with an application menu and nothing else outside a menu stays");
        bar = Bar(@"Ink", @[ Submenu(@"File", @[ Item(@"Open") ]), Sep() ]);
        PASS(MBGatherApplicationMenu(bar, @"Ink") == bar, "a separator alone is nothing to gather");
        bar = Bar(@"", @[ Item(@"Quit") ]);
        PASS(MBGatherApplicationMenu(bar, @"") == bar, "without a name nothing changes");
        PASS(MBGatherApplicationMenu(bar, nil) == bar, "nor with no name at all");
        PASS(MBGatherApplicationMenu(nil, @"Ink") == nil, "no bar at all is fine");
    END_SET("bars that need no gathering")

    START_SET("Quit kept in File")
        MBMenuNode *bar = Bar(@"gs-client", @[ Submenu(@"File", @[ Item(@"New"), Sep(),
                                                                   Item(@"Quit gs-client") ]),
                                               Submenu(@"Edit", @[ Item(@"Copy") ]) ]);
        MBMenuNode *moved = MBMoveQuitToApplicationMenu(bar, @"gs-client");
        PASS_EQUAL(Layout(moved), @">gs-client|>File|>Edit", "an application menu is made at the front");
        PASS_EQUAL(Layout(At(moved, 0)), @"Quit gs-client", "Quit stands in it");
        PASS_EQUAL(At(At(moved, 0), 0).token, @"path of Quit gs-client",
                   "the program's own Quit, still naming its place in the program's menu");
        PASS_EQUAL(Layout(At(moved, 1)), @"New",
                   "File keeps the rest, without the separator that stood before Quit");
        PASS(MBMoveQuitToApplicationMenu(moved, @"gs-client") == moved, "a second pass changes nothing");

        /* Under Eau: an empty, disabled application menu first, as that
           theme makes one; it stays disabled, since the program says so. */
        MBMenuNode *empty = [[[MBMenuNode alloc] initWithTitle:@"gs-client" role:MBMenuRoleSubmenu
                                                 keyEquivalent:nil modifiers:0 enabled:NO
                                                         state:MBMenuStateOff children:@[]
                                                         token:nil] autorelease];
        bar = Bar(@"gs-client", @[ empty, Submenu(@"File", @[ Item(@"Open"), Item(@"Quit") ]) ]);
        moved = MBMoveQuitToApplicationMenu(bar, @"gs-client");
        PASS_EQUAL(Layout(At(moved, 0)), @"Quit", "an empty application menu gets the Quit");
        PASS(!At(moved, 0).enabled, "and keeps the state the program gave it");
        PASS_EQUAL(Layout(moved), @">gs-client|>File", "no second application menu");

        bar = Bar(@"Ink", @[ Submenu(@"Ink", @[ Item(@"About Ink") ]), Submenu(@"File", @[ Item(@"Quit") ]) ]);
        PASS_EQUAL(Layout(At(MBMoveQuitToApplicationMenu(bar, @"Ink"), 0)), @"About Ink|-|Quit",
                   "a separator keeps it apart from what the menu holds");
    END_SET("Quit kept in File")

    START_SET("Quit left where it is")
        MBMenuNode *bar = Bar(@"Ink", @[ Submenu(@"Ink", @[ Item(@"Quit Ink") ]),
                                         Submenu(@"File", @[ Item(@"Quit") ]) ]);
        PASS(MBMoveQuitToApplicationMenu(bar, @"Ink") == bar, "an application menu with Quit keeps its own");
        bar = Bar(@"Workspace", @[ Submenu(@"Workspace", @[ Item(@"About") ]),
                                   Submenu(@"File", @[ Item(@"Open") ]) ]);
        PASS(MBMoveQuitToApplicationMenu(bar, @"Workspace") == bar, "a program without Quit gets none");
        bar = Bar(@"Ink", @[ Submenu(@"File", @[ Item(@"Open") ]), Submenu(@"Edit", @[ Item(@"Quit") ]) ]);
        PASS(MBMoveQuitToApplicationMenu(bar, @"Ink") == bar, "only the first menu's Quit moves");
        bar = Bar(@"Ink", @[ Submenu(@"File", @[ Submenu(@"Recent", @[ Item(@"Quit") ]) ]) ]);
        PASS(MBMoveQuitToApplicationMenu(bar, @"Ink") == bar, "nor one in a submenu of it");
        bar = Bar(@"", @[ Submenu(@"File", @[ Item(@"Quit") ]) ]);
        PASS(MBMoveQuitToApplicationMenu(bar, nil) == bar, "nothing changes without a name");
        bar = Bar(@"Ink", @[]);
        PASS(MBMoveQuitToApplicationMenu(bar, @"Ink") == bar, "nor in an empty bar");
    END_SET("Quit left where it is")

    START_SET("the menus gs-client sends")
        MBMenuNode *plain = Bar(@"gs-client", @[ Item(@"About"), Submenu(@"File", @[ Item(@"New") ]),
                                                 Submenu(@"Edit", @[ Item(@"Cut") ]),
                                                 Key(@"Quit gs-client", @"q", NSCommandKeyMask) ]);
        MBMenuNode *shown = MBNormalizeProgramMenu(plain);
        PASS_EQUAL(Layout(shown), @">gs-client|>File|>Edit", "the default layout");
        PASS_EQUAL(Layout(At(shown, 0)), @"About|Quit gs-client", "About and Quit gathered");
        PASS_EQUAL(shown.title, @"gs-client", "the bar keeps the program's title");

        MBMenuNode *info = Bar(@"gs-client", @[ Submenu(@"Info", @[ Item(@"Info Panel..."),
                                                                    Item(@"Preferences...") ]),
                                                Submenu(@"File", @[ Item(@"New") ]),
                                                Item(@"Quit gs-client") ]);
        PASS_EQUAL(Layout(At(MBNormalizeProgramMenu(info), 0)),
                   @"About gs-client|-|Preferences...|-|Quit gs-client",
                   "an Info submenu is gathered and flattened (Q121)");

        MBMenuNode *fileFirst = Bar(@"gs-client", @[ Submenu(@"File", @[ Item(@"New"),
                                                                         Item(@"Quit gs-client") ]) ]);
        MBMenuNode *fixed = MBNormalizeProgramMenu(fileFirst);
        PASS_EQUAL(Layout(fixed), @">gs-client|>File", "Quit in File moves to the application menu (QUIRKS S05)");
        PASS_EQUAL(Layout(At(fixed, 1)), @"New", "and leaves File");
        PASS_EQUAL(Layout(At(fileFirst, 0)), @"New|Quit gs-client",
                   "the source's value keeps its Quit (Q286)");

        MBMenuNode *noQuit = Bar(@"gs-client", @[ Item(@"About"), Submenu(@"File", @[ Item(@"New") ]) ]);
        PASS_EQUAL(Layout(At(MBNormalizeProgramMenu(noQuit), 0)), @"About",
                   "a program without Quit gets none (Q274)");
        PASS(MBNormalizeProgramMenu(Bar(@"", @[])) != nil, "an empty bar is fine");
    END_SET("the menus gs-client sends")

    START_SET("a program without Quit gets the added menu (Q266, Q031)")
        NSDictionary *chromium = @{ @"window": @7, @"pid": @42, @"class": @"Chromium-browser",
                                    @"instance": @"chromium-browser" };
        MBMenuNode *bar = Bar(@"", @[ Submenu(@"File", @[ Item(@"New Tab") ]),
                                      Submenu(@"Edit", @[ Item(@"Copy") ]) ]);
        MBMenuNode *shown = MBApplyQuitPolicy(bar, chromium, @"Chromium");
        PASS_EQUAL(Layout(shown), @">Chromium|>File|>Edit", "an application menu at the front");
        MBMenuNode *quit = At(At(shown, 0), 0);
        PASS_EQUAL(quit.title, @"Quit Chromium", "with Quit <Name>");
        PASS([quit.keyEquivalent isEqualToString:@"q"] && quit.modifiers == NSCommandKeyMask,
             "on Command-Q");
        PASS_EQUAL(quit.token, @{ @"quit": chromium }, "its token names the program (Q282)");
        PASS(At(shown, 0).role == MBMenuRoleApplicationMenu && quit.role == MBMenuRoleQuit,
             "Menu's own menu and item carry their roles (Q011)");
        PASS(MBApplyQuitPolicy(shown, chromium, @"Chromium") == shown,
             "a second pass adds no second menu (Q011)");
        PASS_EQUAL(Layout(bar), @">File|>Edit", "the source's value is not changed (Q286)");
        MBMenuNode *empty = MBApplyQuitPolicy(Bar(@"", @[]), chromium, @"Chromium");
        PASS_EQUAL(Layout(empty), @">Chromium",
                   "a program whose menus could not be read gets only that menu (Q157, Q102)");
    END_SET("a program without Quit gets the added menu (Q266, Q031)")

    START_SET("Quit found anywhere in the program's menus (Q269, Q271)")
        NSDictionary *app = @{ @"pid": @42, @"class": @"Writer" };
        MBMenuNode *deep = Bar(@"", @[ Submenu(@"File", @[ Item(@"Open") ]),
                                       Submenu(@"Edit", @[ Item(@"Quit") ]) ]);
        PASS(MBApplyQuitPolicy(deep, app, @"Writer") == deep, "a Quit in a later menu stays there");
        MBMenuNode *nested = Bar(@"", @[ Submenu(@"File", @[ Submenu(@"Session", @[
                                                                 Item(@"Beenden") ]) ]) ]);
        PASS(MBApplyQuitPolicy(nested, app, @"Writer") == nested,
             "one in a submenu, in another language, counts (no second Quit)");
        MBMenuNode *keyOnly = Bar(@"", @[ Submenu(@"Tools", @[ Key(@"Leave", @"q",
                                                                   NSControlKeyMask) ]) ]);
        PASS_EQUAL(Layout(At(MBApplyQuitPolicy(keyOnly, app, @"Writer"), 0)), @"Quit Writer",
                   "Control-Q under another label is the Quit, and moves");
        MBMenuNode *fullScreen = Bar(@"", @[ Submenu(@"View", @[ Item(@"Exit Full Screen") ]) ]);
        PASS_EQUAL(Layout(MBApplyQuitPolicy(fullScreen, app, @"Writer")), @">Writer|>View",
                   "Exit Full Screen is no Quit: the added menu comes (Q270)");
        MBMenuNode *tooDeep = Item(@"Quit");
        for (int i = 0; i < 9; i++) {
            tooDeep = Submenu(@"More", @[ tooDeep ]);
        }
        MBMenuNode *far = Bar(@"", @[ Submenu(@"File", @[ tooDeep ]) ]);
        PASS(!MBMenusHaveQuit(far.children), "past eight submenus a Quit is not looked for");
    END_SET("Quit found anywhere in the program's menus (Q269, Q271)")

    START_SET("Quit moved out of a first File menu (Q285, Q268)")
        NSDictionary *gimp = @{ @"pid": @42, @"class": @"Gimp", @"instance": @"gimp" };
        MBMenuNode *quit = Key(@"Quit", @"q", NSCommandKeyMask);
        MBMenuNode *bar = Bar(@"", @[ Submenu(@"File", @[ Item(@"New..."), Sep(), quit ]),
                                      Submenu(@"Edit", @[ Item(@"Undo") ]) ]);
        MBMenuNode *shown = MBApplyQuitPolicy(bar, gimp, @"GIMP");
        PASS_EQUAL(Layout(shown), @">GIMP|>File|>Edit", "a menu named after the program at the front");
        PASS_EQUAL(Layout(At(shown, 0)), @"Quit GIMP", "holding Quit <Name>");
        PASS_EQUAL(At(At(shown, 0), 0).token, quit.token, "with the program's own token");
        PASS_EQUAL(At(At(shown, 0), 0).keyEquivalent, @"q", "and key");
        PASS_EQUAL(Layout(At(shown, 1)), @"New...", "File keeps the rest, the separator goes");
        PASS_EQUAL(Layout(At(bar, 0)), @"New...|-|Quit", "the source's value keeps it (Q286)");
        MBMenuNode *refilled = Bar(@"", @[ Submenu(@"File", @[ Item(@"New..."), Item(@"Open..."),
                                                                Sep(), quit ]),
                                           Submenu(@"Edit", @[ Item(@"Undo") ]) ]);
        PASS_EQUAL(Layout(At(MBApplyQuitPolicy(refilled, gimp, @"GIMP"), 0)), @"Quit GIMP",
                   "a refilled File menu gives up its Quit again (Q268)");
        MBMenuNode *named = Bar(@"", @[ Submenu(@"gimp", @[ Item(@"About"), quit ]),
                                        Submenu(@"File", @[ Item(@"New...") ]) ]);
        PASS(MBApplyQuitPolicy(named, gimp, @"GIMP") == named,
             "a first menu named after the program (any case, class or instance) keeps it");
        MBMenuNode *middle = Bar(@"", @[ Submenu(@"File", @[ quit, Sep(), Item(@"Close") ]) ]);
        PASS_EQUAL(Layout(At(MBApplyQuitPolicy(middle, gimp, @"GIMP"), 1)), @"-|Close",
                   "a separator between other items stays");
    END_SET("Quit moved out of a first File menu (Q285, Q268)")

    START_SET("programs that get neither (Q272-Q275)")
        MBMenuNode *withQuit = Bar(@"", @[ Submenu(@"File", @[ Item(@"New"), Item(@"Quit") ]) ]);
        MBMenuNode *noQuit = Bar(@"", @[ Submenu(@"File", @[ Item(@"New") ]) ]);
        NSDictionary *gnustep = @{ @"pid": @42, @"class": @"GSClient", @"gnustep": @YES };
        PASS(MBApplyQuitPolicy(noQuit, gnustep, @"GSClient") == noQuit,
             "a GNUstep program without Quit gets none (Q274)");
        PASS(MBApplyQuitPolicy(withQuit, gnustep, @"GSClient") == withQuit,
             "nor is its Quit moved here (its importer rule did that)");
        NSDictionary *nameless = @{ @"pid": @42 };
        PASS(MBApplyQuitPolicy(noQuit, nameless, @"") == noQuit,
             "a window nothing names gets nothing (Q275)");
        PASS(MBApplyQuitPolicy(noQuit, nil, @"Writer") == noQuit, "nor a missing record");

        NSDictionary *terminal = @{ @"pid": @42, @"class": @"Gnome-terminal",
                                    @"instance": @"gnome-terminal-server" };
        PASS(MBApplyQuitPolicy(withQuit, terminal, @"Terminal") == withQuit,
             "a terminal's Quit in File stays (Q272)");
        MBMenuNode *added = MBApplyQuitPolicy(noQuit, terminal, @"Terminal");
        PASS_EQUAL(Layout(added), @">Terminal|>File", "a terminal without Quit gets the menu (Q273)");
        PASS([At(At(added, 0), 0).keyEquivalent length] == 0,
             "its Quit takes no key while it has menus of its own");
        NSDictionary *xterm = @{ @"pid": @42, @"class": @"XTerm", @"instance": @"xterm" };
        MBMenuNode *bare = MBApplyQuitPolicy(Bar(@"", @[]), xterm, @"XTerm");
        PASS_EQUAL(At(At(bare, 0), 0).keyEquivalent, @"q",
                   "one without any menus (xterm) gets Command-Q");
    END_SET("programs that get neither (Q272-Q275)")

    START_SET("the bar of each source")
        NSDictionary *record = @{ @"pid": @42, @"class": @"Dbusmenu-client" };
        MBMenuNode *dbus = Bar(@"", @[ Item(@"Loose"),
                                       Submenu(@"File", @[ Item(@"New"), Sep(),
                                                           Key(@"Quit", @"q", NSCommandKeyMask) ]) ]);
        MBMenuNode *shown = MBNormalizeMenuForBar(dbus, NO, record, @"Dbusmenu Client");
        PASS_EQUAL(shown.title, @"App Menu",
                   "an untitled DBusMenu root is titled App Menu (the bar's menu, never drawn)");
        PASS_EQUAL(Layout(shown), @"Loose|>File",
                   "nothing is gathered from it, and a first item without a menu keeps the Quit"
                   " where it is");
        MBMenuNode *dbusFileFirst = Bar(@"", @[ Submenu(@"File", @[ Item(@"New"), Sep(),
                                                    Key(@"Quit", @"q", NSCommandKeyMask) ]) ]);
        MBMenuNode *moved = MBNormalizeMenuForBar(dbusFileFirst, NO, record, @"Dbusmenu Client");
        PASS_EQUAL(Layout(At(moved, 0)), @"Quit Dbusmenu Client", "its Quit moves as \"Quit <Name>\"");
        PASS(MBNormalizeMenuForBar(moved, NO, record, @"Dbusmenu Client") == moved,
             "a second pass changes nothing (Q011)");

        MBMenuNode *gs = Bar(@"gs-client", @[ Submenu(@"File", @[ Item(@"New"),
                                                                  Item(@"Quit gs-client") ]) ]);
        NSDictionary *gsRecord = @{ @"pid": @42, @"class": @"GSClient", @"gnustep": @YES };
        PASS_EQUAL(Layout(At(MBNormalizeMenuForBar(gs, YES, gsRecord, @"Gs Client"), 0)),
                   @"Quit gs-client", "a GNUstep program's menus go through its own rules only");
        PASS(MBNormalizeMenuForBar(Bar(@"", @[]), NO, nil, @"X") != nil,
             "a program's own menus without a window are left alone");
        PASS(MBNormalizeMenuForBar(nil, YES, gsRecord, @"X") == nil, "no menus at all is fine");
    END_SET("the bar of each source")

    START_SET("the File menu in German (Q451)")
        NSDictionary *record = @{ @"pid": @42, @"class": @"Gimp", @"instance": @"gimp" };
        MBMenuNode *german = Bar(@"", @[ Submenu(@"Datei", @[ Item(@"Neu"), Submenu(@"Datei", @[ Item(@"Name") ]),
                                                             Key(@"Beenden", @"q", NSCommandKeyMask) ]),
                                         Submenu(@"Bearbeiten", @[ Item(@"Datei") ]) ]);
        MBMenuNode *shown = MBNormalizeMenuForBar(german, NO, record, @"GIMP");
        PASS_EQUAL(Layout(shown), @">GIMP|>Ablage|>Bearbeiten", "Datei is shown as Ablage");
        PASS_EQUAL(Layout(At(shown, 1)), @"Neu|>Datei", "a submenu called Datei keeps its title");
        PASS_EQUAL(Layout(At(shown, 2)), @"Datei", "and so does an item");
        PASS(MBNormalizeMenuForBar(shown, NO, record, @"GIMP") == shown, "a second pass changes nothing");
        PASS_EQUAL(At(german, 0).title, @"Datei", "the program's own value is left alone");

        MBMenuNode *tokened = Bar(@"", @[ [MBMenuNode submenuWithTitle:@"Datei" role:MBMenuRoleSubmenu
                                                              children:@[ Item(@"Neu") ] token:@"path 0"] ]);
        PASS_EQUAL(At(MBNormalizeMenuForBar(tokened, NO, nil, @"X"), 0).token, @"path 0",
                   "the program still finds its menu by the token");
        MBMenuNode *gnustep = Bar(@"Editor", @[ Submenu(@"Editor", @[ Item(@"Beenden") ]),
                                                Submenu(@"Datei", @[ Item(@"Neu") ]) ]);
        PASS_EQUAL(Layout(MBNormalizeMenuForBar(gnustep, YES, nil, @"Editor")), @">Editor|>Ablage",
                   "a native program's too");
        MBMenuNode *english = Bar(@"", @[ Submenu(@"File", @[ Item(@"New") ]) ]);
        PASS_EQUAL(Layout(MBNormalizeMenuForBar(english, NO, nil, @"X")), @">File",
                   "other languages keep their title");
    END_SET("the File menu in German (Q451)")

    [pool release];
    return 0;
}

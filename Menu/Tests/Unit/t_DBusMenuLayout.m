/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The dbusmenu layout as model values (MBDBusMenuLayout): item
   properties, labels, the empty submenus Electron leaves (holes) and
   filling them, ItemsPropertiesUpdated, the title path of a renumbered
   item, shortcuts remembered across windows, and malformed answers. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBDBusMenuLayout.h"
#import "MBMenuNode.h"

static NSArray *Item(int number, NSDictionary *properties, NSArray *children)
{
    return @[ @(number), properties, children ?: @[] ];
}

/* What dbusmenu-client exports. */
static NSArray *ClientLayout(BOOL holes)
{
    NSDictionary *sub = @{ @"children-display": @"submenu" };
    NSArray *file = Item(1, @{ @"label": @"_File", @"children-display": @"submenu" }, holes ? @[] : @[
        Item(10, @{ @"label": @"New", @"shortcut": @[ @[ @"Control", @"n" ] ] }, nil),
        Item(12, @{ @"type": @"separator" }, nil),
        Item(13, @{ @"label": @"Quit", @"shortcut": @[ @[ @"Control", @"q" ] ] }, nil)
    ]);
    NSArray *edit = Item(2, @{ @"label": @"Edit", @"children-display": @"submenu",
                               @"enabled": @NO }, holes ? @[] : @[
        Item(20, @{ @"label": @"Cut", @"enabled": @NO }, nil),
        Item(21, @{ @"label": @"Hidden", @"visible": @NO }, nil),
        Item(22, @{ @"label": @"Paste", @"accel": @"<Primary>v" }, nil)
    ]);
    NSArray *view = Item(3, @{ @"label": @"View" }, @[
        Item(30, @{ @"label": @"Toolbar", @"toggle-type": @"checkmark", @"toggle-state": @1 }, nil),
        Item(31, @{ @"label": @"Sidebar", @"toggle-type": @"radio", @"toggle-state": @0 }, nil),
        Item(32, @{ @"label": @"Mixed", @"toggle-type": @"checkmark", @"toggle-state": @(-1) }, nil),
        Item(33, sub, nil)
    ]);
    return Item(0, @{ @"children-display": @"submenu" }, @[ file, edit, view ]);
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("labels and properties")
        PASS_EQUAL(MBDBusMenuLabel(@"_File"), @"File", "the mnemonic marker goes");
        PASS_EQUAL(MBDBusMenuLabel(@"Save__As"), @"Save_As", "a doubled underscore is one");
        PASS_EQUAL(MBDBusMenuLabel(@"a_b_c"), @"abc", "every marker goes");
        PASS_EQUAL(MBDBusMenuLabel(@3), @"", "a label of the wrong type is empty");
        NSArray *old = @[ @5, @[ @{ @"label": @"A" }, @{ @"enabled": @NO }, @"junk" ], @[] ];
        NSDictionary *merged = MBDBusItemProperties(old);
        PASS([merged[@"label"] isEqual:@"A"] && [merged[@"enabled"] isEqual:@NO],
             "properties as an array of one-entry dictionaries");
        PASS([MBDBusItemProperties(@"junk") count] == 0
             && [MBDBusItemProperties(@[ @"x", @{}, @[] ]) count] == 0,
             "not an item: no properties");
    END_SET("labels and properties")

    START_SET("layout to nodes")
        MBDBusShortcutMemory *memory = [[MBDBusShortcutMemory new] autorelease];
        MBMenuNode *root = MBDBusMenuFromLayout(ClientLayout(NO), @":1.5", @"/menu", memory);
        NSArray *menus = root.children;
        PASS([menus count] == 3, "three menus");
        MBMenuNode *file = menus[0];
        PASS([file.title isEqual:@"File"] && file.children != nil && file.enabled,
             "a submenu by children-display, its label without the marker");
        MBMenuNode *quit = file.children[2];
        PASS([file.children[1] isSeparator], "a separator by its type");
        PASS([quit.keyEquivalent isEqual:@"q"] && quit.modifiers == NSCommandKeyMask,
             "Control is shown as Command (Q232)");
        PASS(quit.shortcutViaMenu, "an item with a key is chosen through Menu's grab");
        NSDictionary *token = quit.token;
        PASS([token[@"dbus"] boolValue] && [token[@"service"] isEqual:@":1.5"]
             && [token[@"path"] isEqual:@"/menu"] && [token[@"id"] isEqual:@13]
             && [token[@"titles"] isEqual:(@[ @"File", @"Quit" ])],
             "the token: service, path, id and title path");
        MBMenuNode *edit = menus[1];
        PASS(edit.enabled, "a disabled submenu is shown enabled (Q166)");
        PASS([edit.children count] == 2, "an invisible item is left out");
        PASS(![edit.children[0] enabled], "a disabled item");
        PASS([[edit.children[1] keyEquivalent] isEqual:@"v"], "the accel property");
        MBMenuNode *view = menus[2];
        PASS(((MBMenuNode *)view.children[0]).state == MBMenuStateOn
             && ((MBMenuNode *)view.children[1]).state == MBMenuStateOff
             && ((MBMenuNode *)view.children[2]).state == MBMenuStateMixed, "check and radio states");
        MBMenuNode *empty = view.children[3];
        PASS(empty.children != nil && [empty.children count] == 0 && [empty.title isEqual:@""],
             "a submenu still empty");
        PASS([view.token[@"id"] isEqual:@3], "a submenu has its id for AboutToShow");
        PASS(MBDBusMenuFromLayout(@"junk", @":1.5", @"/menu", nil) == nil
             && MBDBusMenuFromLayout(@[ @"0", @{}, @[] ], @":1.5", @"/menu", nil) == nil,
             "a malformed root gives no menus");
        NSArray *bad = Item(0, @{}, @[ @"junk", @[ @1 ], Item(4, @{ @"label": @7 }, nil) ]);
        MBMenuNode *badRoot = MBDBusMenuFromLayout(bad, @":1.5", @"/menu", nil);
        PASS([badRoot.children count] == 1 && [[badRoot.children[0] title] isEqual:@""],
             "malformed items are left out, a wrong label is empty (Q165)");
    END_SET("layout to nodes")

    START_SET("shortcuts remembered (Q231)")
        MBDBusShortcutMemory *memory = [[MBDBusShortcutMemory new] autorelease];
        MBDBusMenuFromLayout(ClientLayout(NO), @":1.5", @"/menu/1", memory);
        NSArray *bare = Item(0, @{}, @[ Item(1, @{ @"label": @"File" }, @[
            Item(10, @{ @"label": @"New" }, nil) ]) ]);
        MBMenuNode *other = MBDBusMenuFromLayout(bare, @":1.5", @"/menu/2", memory);
        MBMenuNode *item = [other.children[0] children][0];
        PASS([item.keyEquivalent isEqual:@"n"] && item.modifiers == NSCommandKeyMask,
             "another window of the program gets the key it left out");
        MBMenuNode *stranger = MBDBusMenuFromLayout(bare, @":1.9", @"/menu/2", memory);
        PASS([[[stranger.children[0] children][0] keyEquivalent] length] == 0,
             "another program does not");
        for (int i = 0; i < 40; i++) {
            [memory rememberKey:@"x" modifiers:0 service:[NSString stringWithFormat:@":2.%d", i]
                           item:@1];
        }
        NSString *key = nil;
        NSUInteger mods = 0;
        PASS(![memory recallService:@":1.5" item:@10 key:&key modifiers:&mods]
             && [memory recallService:@":2.39" item:@1 key:&key modifiers:&mods],
             "at most 32 programs, the oldest forgotten");
    END_SET("shortcuts remembered (Q231)")

    START_SET("shortcuts across windows of Chromium and Brave")
        /* A window of the program that lists "Neuer Tab" with its key, and
           others that leave it out, as Chromium does for some windows. */
        NSArray *full = Item(0, @{}, @[ Item(13, @{ @"label": @"_Datei" }, @[
            Item(1, @{ @"label": @"Neuer _Tab", @"shortcut": @[ @[ @"Control", @"t" ] ] }, nil),
            Item(2, @{ @"label": @"_Neues Fenster", @"shortcut": @[ @[ @"Control", @"n" ] ] },
                 nil),
            Item(3, @{ @"label": @"_Downloads", @"shortcut": @[ @[ @"Control", @"j" ] ] },
                 nil) ]) ]);
        MBDBusShortcutMemory *memory = [[MBDBusShortcutMemory new] autorelease];
        NSUInteger before = memory.changes;
        MBDBusMenuFromLayout(full, @":1.7", @"/menu/1", memory);
        PASS(memory.changes > before, "reading shortcuts is a change of what is known");
        before = memory.changes;
        MBDBusMenuFromLayout(full, @":1.7", @"/menu/3", memory);
        PASS(memory.changes == before, "reading the same ones again is none");

        /* The ids of the other window differ (it has other history items
           ahead of them): the title says what an item is. */
        NSArray *shifted = Item(0, @{}, @[ Item(13, @{ @"label": @"_Datei" }, @[
            Item(21, @{ @"label": @"Neuer _Tab" }, nil),
            Item(22, @{ @"label": @"_Neues Fenster" }, nil),
            Item(3, @{ @"label": @"Show _full history" }, nil) ]) ]);
        MBMenuNode *other = MBDBusMenuFromLayout(shifted, @":1.7", @"/menu/2", memory);
        NSArray *items = [other.children[0] children];
        PASS([[items[0] keyEquivalent] isEqual:@"t"] && [items[0] modifiers] == NSCommandKeyMask,
             "Neuer Tab gets its key from its title when its id is another");
        PASS([[items[1] keyEquivalent] isEqual:@"n"], "so does Neues Fenster");
        PASS([[items[2] keyEquivalent] length] == 0,
             "an id that was another item in the other window gives it no key");

        /* The window read first had none and the program's other window,
           read later, taught them: asking again gets them. */
        MBDBusShortcutMemory *late = [[MBDBusShortcutMemory new] autorelease];
        NSArray *bare = Item(0, @{}, @[ Item(13, @{ @"label": @"_Datei" }, @[
            Item(1, @{ @"label": @"Neuer _Tab" }, nil) ]) ]);
        MBMenuNode *first = MBDBusMenuFromLayout(bare, @":1.8", @"/menu/1", late);
        PASS([[[first.children[0] children][0] keyEquivalent] length] == 0,
             "nothing is known when the first window is read");
        NSUInteger known = late.changes;
        MBDBusMenuFromLayout(full, @":1.8", @"/menu/2", late);
        PASS(late.changes != known, "the second window teaches the first one's key");
        first = MBDBusMenuFromLayout(bare, @":1.8", @"/menu/1", late);
        PASS([[[first.children[0] children][0] keyEquivalent] isEqual:@"t"],
             "and the first window built again has it");
    END_SET("shortcuts across windows of Chromium and Brave")

    START_SET("a program that numbers its items anew on each rebuild")
        /* Chromium gives the items of a rebuilt menu new ids: a day of tab
           changes must not keep every id it ever used. */
        MBDBusShortcutMemory *memory = [[MBDBusShortcutMemory new] autorelease];
        for (int round = 0; round < 3000; round++) {
            NSAutoreleasePool *inner = [NSAutoreleasePool new];
            int base = 100 + round * 3;
            NSArray *rebuilt = Item(0, @{}, @[ Item(base, @{ @"label": @"_Datei" }, @[
                Item(base + 1, @{ @"label": @"Neuer _Tab", @"shortcut": @[ @[ @"Control", @"t" ] ] },
                     nil),
                Item(base + 2, @{ @"label": @"_Downloads", @"shortcut": @[ @[ @"Control", @"j" ] ] },
                     nil) ]) ]);
            MBDBusMenuFromLayout(rebuilt, @":1.9", @"/menu/1", memory);
            [inner release];
        }
        PASS([memory entriesForService:@":1.9"] <= 1024,
             "what is kept stays bounded (%lu entries)",
             (unsigned long)[memory entriesForService:@":1.9"]);
        NSArray *bare = Item(0, @{}, @[ Item(99000, @{ @"label": @"_Datei" }, @[
            Item(99001, @{ @"label": @"Neuer _Tab" }, nil) ]) ]);
        MBMenuNode *menu = MBDBusMenuFromLayout(bare, @":1.9", @"/menu/2", memory);
        PASS([[[menu.children[0] children][0] keyEquivalent] isEqual:@"t"],
             "a window that leaves the key out still gets it by its title");
    END_SET("a program that numbers its items anew on each rebuild")

    START_SET("holes (Q156)")
        NSArray *layout = ClientLayout(YES);
        NSArray *holes = MBDBusLayoutHoles(layout, MBDBusMenuMaxDepth);
        PASS([holes isEqual:(@[ @1, @2, @33 ])], "the empty submenus, the root never");
        PASS([MBDBusLayoutHoles(layout, 1) isEqual:(@[ @1, @2 ])], "only as deep as asked");
        NSArray *fileItems = @[ Item(10, @{ @"label": @"New" }, nil) ];
        id filled = MBDBusLayoutReplacingChildren(layout, @1,
                                                  Item(1, @{ @"label": @"ignored" }, fileItems));
        NSDictionary *fileProperties = MBDBusItemProperties(MBDBusLayoutItem(filled, @1));
        PASS([MBDBusLayoutItem(filled, @10) count] == 3
             && [fileProperties[@"label"] isEqual:@"_File"],
             "children filled in, the item's own properties kept");
        PASS([MBDBusLayoutHoles(filled, MBDBusMenuMaxDepth) isEqual:(@[ @2, @33 ])],
             "a filled submenu is no hole");
        PASS(MBDBusLayoutReplacingChildren(layout, @99, Item(99, @{}, fileItems)) == layout,
             "an item not in the layout changes nothing");
        PASS(MBDBusLayoutReplacingChildren(layout, @1, @"junk") == layout,
             "a malformed subtree changes nothing");
    END_SET("holes (Q156)")

    START_SET("ItemsPropertiesUpdated")
        NSArray *layout = ClientLayout(NO);
        id changed = MBDBusLayoutWithProperties(layout,
            @[ @[ @20, @{ @"enabled": @YES, @"label": @"Cut Now" } ], @"junk" ],
            @[ @[ @22, @[ @"accel" ] ] ]);
        MBMenuNode *root = MBDBusMenuFromLayout(changed, @":1.5", @"/m", nil);
        MBMenuNode *edit = root.children[1];
        PASS([[edit.children[0] title] isEqual:@"Cut Now"] && [edit.children[0] enabled],
             "updated properties merged");
        PASS([[edit.children[1] keyEquivalent] length] == 0, "removed properties taken out");
        PASS(MBDBusLayoutWithProperties(layout, @[], @[]) == layout
             && MBDBusLayoutWithProperties(layout, @[ @"junk" ], nil) == layout,
             "nothing to change keeps the value");
        MBMenuNode *before = MBDBusMenuFromLayout(layout, @":1.5", @"/m", nil);
        id disabled = MBDBusLayoutWithProperties(layout, @[ @[ @22, @{ @"enabled": @NO } ] ], nil);
        MBMenuNode *after = MBDBusMenuFromLayout(disabled, @":1.5", @"/m", nil);
        PASS(MBMenuDiff(before.children, after.children) == MBMenuChangeStates,
             "an enabled change is a change of states only");
    END_SET("ItemsPropertiesUpdated")

    START_SET("title paths (Q162)")
        NSArray *layout = ClientLayout(NO);
        PASS_EQUAL(MBDBusLayoutItemAt(layout, @[ @"File", @"Quit" ], @[ @0, @0 ]), @13, "File, Quit");
        NSArray *renumbered = Item(0, @{}, @[ Item(7, @{ @"label": @"_File" }, @[
            Item(70, @{ @"label": @"Hidden Quit", @"visible": @NO }, nil),
            Item(71, @{ @"label": @"Quit" }, nil) ]) ]);
        PASS_EQUAL(MBDBusLayoutItemAt(renumbered, @[ @"File", @"Quit" ], @[ @0, @0 ]), @71,
                   "the same titles after renumbering give the new id");
        PASS(MBDBusLayoutItemAt(renumbered, @[ @"File", @"Hidden Quit" ], @[ @0, @0 ]) == nil,
             "an invisible item is not found");
        PASS(MBDBusLayoutItemAt(layout, @[ @"Gone" ], @[ @0 ]) == nil
             && MBDBusLayoutItemAt(nil, @[ @"File" ], @[ @0 ]) == nil
             && MBDBusLayoutItemAt(layout, @[], @[]) == nil, "nothing found");
    END_SET("title paths (Q162)")

    START_SET("items of the same title")
        NSDictionary *page = @{ @"label": @"Page" };
        NSArray *layout = Item(0, @{}, @[ Item(1, @{ @"label": @"History" }, @[
            Item(10, page, nil), Item(11, @{ @"label": @"Page", @"visible": @NO }, nil),
            Item(12, page, nil), Item(13, page, nil) ]) ]);
        MBMenuNode *history = [MBDBusMenuFromLayout(layout, @":1.5", @"/menu", nil) children][0];
        NSMutableArray *numbers = [NSMutableArray array];
        for (MBMenuNode *node in history.children) {
            [numbers addObject:MBDBusLayoutItemAt(layout, node.token[@"titles"],
                                                  node.token[@"places"]) ?: @"none"];
        }
        PASS_EQUAL(numbers, (@[ @10, @12, @13 ]), "each is found, not the first of them");
        PASS(MBDBusLayoutItemAt(layout, @[ @"History", @"Page" ], @[ @0, @3 ]) == nil,
             "one more than there are is none");
    END_SET("items of the same title")

    START_SET("separators around items that are not shown")
        NSDictionary *line = @{ @"type": @"separator" };
        NSDictionary *hidden = @{ @"label": @"Hidden", @"visible": @NO };
        NSArray *layout = Item(0, @{}, @[ Item(1, @{ @"label": @"Edit" }, @[
            Item(10, line, nil), Item(11, hidden, nil), Item(12, line, nil),
            Item(13, @{ @"label": @"Undo" }, nil), Item(14, line, nil), Item(15, hidden, nil),
            Item(16, line, nil), Item(17, @{ @"label": @"Cut" }, nil), Item(18, line, nil) ]) ]);
        MBMenuNode *edit = [MBDBusMenuFromLayout(layout, @":1.5", @"/menu", nil) children][0];
        NSMutableArray *titles = [NSMutableArray array];
        for (MBMenuNode *node in edit.children) {
            [titles addObject:[node isSeparator] ? @"-" : node.title];
        }
        PASS_EQUAL(titles, (@[ @"Undo", @"-", @"Cut" ]), "none first, last or twice");
    END_SET("separators around items that are not shown")

    [pool release];
    return 0;
}

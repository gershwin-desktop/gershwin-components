/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The menus of GTK programs (org.gtk.Menus, org.gtk.Actions) as model
   values: sections, submenus, actions and their states, the changes the
   program announces, and damaged or endless menus.  Headless. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBGMenuModel.h"
#import "MBMenuNode.h"

/* "File(New,-,Quit)", nested. */
static NSString *Outline(NSArray *nodes)
{
    NSMutableArray *parts = [NSMutableArray array];
    for (MBMenuNode *node in nodes) {
        NSString *text = [node isSeparator] ? @"-" : node.title;
        if (node.children != nil) {
            text = [NSString stringWithFormat:@"%@(%@)", text, Outline(node.children)];
        }
        [parts addObject:text];
    }
    return [parts componentsJoinedByString:@","];
}

static NSDictionary *Labeled(NSString *label, NSString *action)
{
    return @{ @"label": label, @"action": action };
}

static NSDictionary *Link(NSString *kind, NSString *label, int group, int menu)
{
    return @{ kind: @[ @(group), @(menu) ], @"label": label };
}

static MBGMenuModel *Program(void)
{
    MBGMenuModel *model = [[[MBGMenuModel alloc] initWithPath:@"/app/menus/menubar"
                                                  application:@"/app" window:@"/app/window/1"]
                              autorelease];
    [model takeGroupsToAsk];
    [model addMenus:@[
        @[ @0, @0, @[ Link(@":submenu", @"_File", 0, 1), Link(@":submenu", @"_View", 1, 0) ] ],
        @[ @0, @1, @[ Link(@":section", @"", 0, 2), Link(@":section", @"", 0, 3) ] ],
        @[ @0, @2, @[ @{ @"label": @"_New", @"action": @"app.new", @"accel": @"<Primary>n" },
                      Labeled(@"Missing", @"app.gone") ] ],
        @[ @0, @3, @[ Labeled(@"_Quit", @"app.quit") ] ] ]];
    [model takeGroupsToAsk];
    [model addMenus:@[ @[ @1, @0, @[
        Labeled(@"Toolbar", @"win.toolbar"),
        @{ @"label": @"Left", @"action": @"win.align", @"target": @"left" },
        @{ @"label": @"Right", @"action": @"win.align", @"target": @"right" },
        @{ @"label": @"Only With Text", @"action": @"win.text", @"hidden-when": @"action-disabled" }
    ] ] ]];
    [model setActions:@{ @"new": @[ @YES, @"", @[] ], @"quit": @[ @NO, @"", @[] ] }
               ofPath:@"/app"];
    [model setActions:@{ @"toolbar": @[ @YES, @"", @[ @YES ] ],
                         @"align": @[ @YES, @"s", @[ @"right" ] ],
                         @"text": @[ @NO, @"", @[] ] }
               ofPath:@"/app/window/1"];
    return model;
}

static MBMenuNode *At(MBGMenuModel *model, NSUInteger menu, NSUInteger item)
{
    return [[[model root].children objectAtIndex:menu] children][item];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("menus")
        MBGMenuModel *model = [[[MBGMenuModel alloc] initWithPath:@"/m" application:nil
                                                           window:nil] autorelease];
        PASS_EQUAL([model takeGroupsToAsk], (@[ @0 ]), "group 0 is asked for first");
        PASS([model root] == nil, "nothing known: no menus");
        [model addMenus:@[ @[ @0, @0, @[ Link(@":submenu", @"File", 5, 0),
                                         Link(@":submenu", @"Edit", 3, 1) ] ] ]];
        PASS_EQUAL([model takeGroupsToAsk], (@[ @3, @5 ]), "then those the menus refer to");
        PASS([[model takeGroupsToAsk] count] == 0, "each only once");
        PASS_EQUAL([model askedGroups], (@[ @0, @3, @5 ]), "all are remembered for the end");

        model = Program();
        PASS_EQUAL(Outline([model root].children),
                   @"File(New,Missing,-,Quit),View(Toolbar,Left,Right)",
                   "sections in line with a separator, no mnemonic markers (Q180)");
        MBMenuNode *new = At(model, 0, 0);
        PASS([new.keyEquivalent isEqual:@"n"] && new.modifiers == NSCommandKeyMask
             && new.shortcutViaMenu, "Control-N is shown as Command-N");
    END_SET("menus")

    START_SET("actions")
        MBGMenuModel *model = Program();
        PASS_EQUAL([model actionPaths], (@[ @"/app", @"/app/window/1", @"/app/menus/menubar" ]),
                   "where the actions are exported (Q176)");
        PASS(At(model, 0, 0).enabled && !At(model, 0, 3).enabled, "enabled as the action is");
        PASS(!At(model, 0, 1).enabled, "an action the program does not have is disabled");
        PASS(At(model, 1, 0).state == MBMenuStateOn, "a switch that is on (Q185)");
        PASS(At(model, 1, 1).state == MBMenuStateOff && At(model, 1, 2).state == MBMenuStateOn,
             "of a group the item whose value the state is");
        PASS_EQUAL(At(model, 1, 2).token,
                   (@{ @"gtk": @YES, @"path": @"/app/window/1", @"action": @"align",
                       @"parameter": @"s", @"target": @"right" }),
                   "its token says what to run with which value (Q183)");
        PASS(At(model, 0, 0).token[@"target"] == nil, "none without a value");

        [model applyActionChanges:@[ @[ @"new" ], @{ @"quit": @YES }, @{}, @{} ] ofPath:@"/app"];
        PASS(!At(model, 0, 0).enabled && At(model, 0, 3).enabled, "one gone, one enabled");
        [model applyActionChanges:@[ @[], @{ @"text": @YES }, @{ @"align": @"left" },
                                     @{ @"more": @[ @YES, @"", @[] ] } ]
                           ofPath:@"/app/window/1"];
        PASS(At(model, 1, 1).state == MBMenuStateOn && At(model, 1, 2).state == MBMenuStateOff,
             "another choice of the group");
        PASS_EQUAL(Outline([[model root].children[1] children]),
                   @"Toolbar,Left,Right,Only With Text", "an item shown while it can be used");
    END_SET("actions")

    START_SET("changes")
        MBGMenuModel *model = Program();
        [model applyMenuChanges:@[ @[ @0, @2, @1, @1, @[ Labeled(@"Open", @"app.open"),
                                                         Labeled(@"Save", @"app.save") ] ] ]];
        PASS_EQUAL(Outline([[model root].children[0] children]), @"New,Open,Save,-,Quit",
                   "items taken out and put in at their place");
        [model applyMenuChanges:@[ @[ @0, @3, @0, @1, @[] ] ]];
        PASS_EQUAL(Outline([[model root].children[0] children]), @"New,Open,Save",
                   "no separator for a section without items");
        [model applyMenuChanges:@[ @[ @0, @3, @0, @0, @[ Link(@":submenu", @"More", 9, 0) ] ] ]];
        PASS_EQUAL([model takeGroupsToAsk], (@[ @9 ]), "a new submenu's group is asked for");
        [model applyMenuChanges:@[ @[ @0, @0, @0, @2, @[] ] ]];
        PASS([model root] == nil, "a program that takes all its menus away has none");
    END_SET("changes")

    START_SET("damaged and endless menus (Q179)")
        MBGMenuModel *model = Program();
        NSArray *before = [model root].children;
        [model applyMenuChanges:@[ @[ @0, @2, @9, @1, @[] ], @[ @0, @2, @0, @99, @[] ],
                                   @[ @77, @0, @0, @0, @[ Labeled(@"Late", @"app.new") ] ],
                                   @[ @"a", @0, @0, @0, @[] ], @"junk", @[] ]];
        [model applyMenuChanges:@"junk"];
        [model applyActionChanges:@[ @"junk", @"junk", @"junk", @"junk" ] ofPath:@"/app"];
        [model applyActionChanges:@[] ofPath:@"/app"];
        PASS(MBMenuDiff(before, [model root].children) == MBMenuChangeNone,
             "changes that fit nothing change nothing");
        [model addMenus:@[ @"junk", @[ @3 ], @[ @3, @0, @"junk" ], @[ @3, @1, @[ @"junk" ] ] ]];
        [model setActions:@{ @"new": @"junk", @"quit": @[ @YES ] } ofPath:@"/app"];
        PASS([[model root].children count] == 2 && !At(model, 0, 0).enabled,
             "nor do actions without a description");

        model = [[[MBGMenuModel alloc] initWithPath:@"/m" application:nil window:nil] autorelease];
        [model takeGroupsToAsk];
        [model addMenus:@[
            @[ @0, @0, @[ Link(@":submenu", @"File", 0, 1) ] ],
            @[ @0, @1, @[ Labeled(@"New", @"app.new"), Link(@":section", @"", 0, 1),
                          Link(@":submenu", @"Again", 0, 1), Link(@":submenu", @"Bar", 0, 0) ] ] ]];
        PASS_EQUAL(Outline([model root].children), @"File(New,Again(),Bar())",
                   "a menu inside itself ends there");
        NSMutableArray *menus = [NSMutableArray array];
        for (int i = 0; i < 40; i++) {
            [menus addObject:@[ @0, @(i), @[ Link(@":submenu", @"a", 0, i + 1),
                                             Link(@":submenu", @"b", 0, i + 1) ] ]];
        }
        [model addMenus:menus];
        NSDate *start = [NSDate date];
        [model root];
        PASS(-[start timeIntervalSinceNow] < 2, "menus that double at each step end soon");
    END_SET("damaged and endless menus (Q179)")

    [pool release];
    return 0;
}
